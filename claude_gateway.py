#!/usr/bin/env python3

import json
import math
import os
from typing import Any

import httpx
import uvicorn
from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse, Response, StreamingResponse


UPSTREAM_BASE_URL = os.environ.get(
    "CLAUDE_GATEWAY_UPSTREAM_BASE_URL", "http://127.0.0.1:8766/codex"
).rstrip("/")
LISTEN_HOST = os.environ.get("CLAUDE_GATEWAY_HOST", "127.0.0.1")
LISTEN_PORT = int(os.environ.get("CLAUDE_GATEWAY_PORT", "8765"))

MESSAGE_STRIP_FIELDS = {
    "metadata",
    "container",
    "context_management",
    "mcp_servers",
    "service_tier",
}

app = FastAPI(title="Codex Claude Gateway")


def _forward_headers(request: Request) -> dict[str, str]:
    allowed = {
        "authorization",
        "content-type",
        "anthropic-version",
        "anthropic-beta",
        "x-api-key",
        "accept",
    }
    return {key: value for key, value in request.headers.items() if key.lower() in allowed}


def _sanitize_messages_payload(payload: dict[str, Any]) -> dict[str, Any]:
    cleaned = dict(payload)
    for key in MESSAGE_STRIP_FIELDS:
        cleaned.pop(key, None)
    return cleaned


def _collect_text_size(value: Any) -> int:
    if value is None:
        return 0
    if isinstance(value, str):
        return len(value)
    if isinstance(value, bool):
        return 4 if value else 5
    if isinstance(value, (int, float)):
        return len(str(value))
    if isinstance(value, list):
        return sum(_collect_text_size(item) for item in value)
    if isinstance(value, dict):
        total = 0
        for key, item in value.items():
            total += len(str(key))
            total += _collect_text_size(item)
        return total
    return len(str(value))


def _estimate_input_tokens(payload: dict[str, Any]) -> int:
    # Anthropic documents token counting as an estimate; use a simple 4-char heuristic.
    relevant = {
        "model": payload.get("model"),
        "system": payload.get("system"),
        "messages": payload.get("messages"),
        "tools": payload.get("tools"),
        "tool_choice": payload.get("tool_choice"),
        "thinking": payload.get("thinking"),
    }
    char_count = _collect_text_size(relevant)
    return max(1, math.ceil(char_count / 4))


def _normalize_anthropic_stream_event(
    event_name: str | None, data_lines: list[str]
) -> bytes:
    if not data_lines:
        return b""

    data = "\n".join(data_lines)
    if data == "[DONE]":
        return b""

    try:
        payload = json.loads(data)
    except json.JSONDecodeError:
        payload = None

    if isinstance(payload, dict):
        if event_name == "message_start":
            message = payload.get("message")
            if isinstance(message, dict):
                message.setdefault("content", [])
                message.setdefault("stop_reason", None)
                message.setdefault("stop_sequence", None)
                usage = message.get("usage")
                if isinstance(usage, dict):
                    usage.setdefault("input_tokens", 0)
                    usage.setdefault("output_tokens", 0)
        elif event_name == "content_block_delta":
            delta = payload.get("delta")
            if isinstance(delta, dict) and delta.get("type") == "text":
                delta["type"] = "text_delta"

        data = json.dumps(payload, separators=(",", ":"))

    lines: list[str] = []
    if event_name:
        lines.append(f"event: {event_name}")
    lines.append(f"data: {data}")
    return ("\n".join(lines) + "\n\n").encode("utf-8")


async def _proxy_json(
    method: str, path: str, request: Request, payload: dict[str, Any]
) -> Response:
    headers = _forward_headers(request)
    url = f"{UPSTREAM_BASE_URL}{path}"
    async with httpx.AsyncClient(timeout=300.0) as client:
        response = await client.request(
            method,
            url,
            headers=headers,
            params=request.query_params,
            json=payload,
        )

    content_type = response.headers.get("content-type", "application/json")
    return Response(
        content=response.content,
        status_code=response.status_code,
        media_type=content_type,
    )


@app.post("/codex/v1/messages")
async def create_message(request: Request) -> Response:
    payload = _sanitize_messages_payload(await request.json())
    headers = _forward_headers(request)
    url = f"{UPSTREAM_BASE_URL}/v1/messages"
    wants_stream = bool(payload.get("stream"))

    if wants_stream:
        client = httpx.AsyncClient(timeout=httpx.Timeout(None))
        upstream_request = client.build_request(
            "POST",
            url,
            headers=headers,
            params=request.query_params,
            json=payload,
        )
        upstream = await client.send(upstream_request, stream=True)

        if upstream.status_code >= 400:
            try:
                body = await upstream.aread()
            finally:
                await upstream.aclose()
                await client.aclose()
            return Response(
                content=body,
                status_code=upstream.status_code,
                media_type=upstream.headers.get("content-type", "application/json"),
            )

        async def stream() -> Any:
            try:
                event_name: str | None = None
                data_lines: list[str] = []

                async for line in upstream.aiter_lines():
                    if not line:
                        chunk = _normalize_anthropic_stream_event(event_name, data_lines)
                        if chunk:
                            yield chunk
                        event_name = None
                        data_lines = []
                        continue

                    if line.startswith("event:"):
                        event_name = line.partition(":")[2].strip()
                    elif line.startswith("data:"):
                        data_lines.append(line.partition(":")[2].lstrip())

                chunk = _normalize_anthropic_stream_event(event_name, data_lines)
                if chunk:
                    yield chunk
            except httpx.ReadError:
                return
            finally:
                await upstream.aclose()
                await client.aclose()

        response = StreamingResponse(
            stream(),
            status_code=upstream.status_code,
            media_type=upstream.headers.get("content-type", "text/event-stream"),
        )
        cache_control = upstream.headers.get("cache-control")
        if cache_control:
            response.headers["cache-control"] = cache_control
        return response

    return await _proxy_json("POST", "/v1/messages", request, payload)


@app.post("/codex/v1/messages/count_tokens")
async def count_tokens(request: Request) -> Response:
    payload = _sanitize_messages_payload(await request.json())
    return JSONResponse({"input_tokens": _estimate_input_tokens(payload)})


@app.api_route("/codex/{path:path}", methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"])
async def proxy_other(path: str, request: Request) -> Response:
    url = f"{UPSTREAM_BASE_URL}/{path}"
    headers = _forward_headers(request)
    body = await request.body()
    async with httpx.AsyncClient(timeout=300.0) as client:
        response = await client.request(
            request.method,
            url,
            headers=headers,
            params=request.query_params,
            content=body if body else None,
        )
    return Response(
        content=response.content,
        status_code=response.status_code,
        media_type=response.headers.get("content-type", "application/json"),
    )


@app.get("/health")
async def health() -> dict[str, Any]:
    return {
        "status": "ok",
        "service": "codex-claude-gateway",
        "upstream_base_url": UPSTREAM_BASE_URL,
    }


if __name__ == "__main__":
    uvicorn.run(app, host=LISTEN_HOST, port=LISTEN_PORT)
