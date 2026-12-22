from flask import Flask
app = Flask(__name__)


@app.get("/<path:p>")
def any_path(p):
    return "ok"
