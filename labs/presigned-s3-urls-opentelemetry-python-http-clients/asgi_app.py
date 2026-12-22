from fastapi import FastAPI
app = FastAPI()


@app.get("/{p:path}")
def any_path(p: str):
    return "ok"
