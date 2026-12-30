import json
B=json.dumps({"id":"x","object":"chat.completion","created":1,"model":"stub","choices":[{"index":0,"message":{"role":"assistant","content":"hello there"},"finish_reason":"stop"}],"usage":{"prompt_tokens":10,"completion_tokens":2,"total_tokens":12}}).encode()
async def app(scope,receive,send):
    if scope["type"]!="http":
        return
    while True:
        m=await receive()
        if not m.get("more_body"): break
    await send({"type":"http.response.start","status":200,"headers":[(b"content-type",b"application/json"),(b"content-length",str(len(B)).encode())]})
    await send({"type":"http.response.body","body":B})
