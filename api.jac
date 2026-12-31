"""The host's HTTP API. Every path takes the deployment's key, in the x-jac-key
header."""

import json;
import time;
import from stdjac { CodecError, Request, Response, decode, encode }

glob STATUS: dict[str, int] = {
    "invalid": 400,
    "not_found": 404,
    "name_taken": 409,
    "busy": 409,
    "ended": 409,
    "isolation_unavailable": 422,
    "limit_unavailable": 422,
    "full": 503,
};

obj Extend {
    has seconds: int;
}

def said(status: int, body: any) -> Response;
def told(a: Answer) -> Response;
def body_of(asked: Request) -> any;
def unread(given: any, known: any, at: str = "") -> str;

@restspec(method=HTTPMethod.PUT, path="/v1/sandboxes/{name}")
def put_sandbox(asked: Request, name: str) -> Response;

@restspec(method=HTTPMethod.GET, path="/v1/sandboxes/{name}")
def get_sandbox(asked: Request, name: str) -> Response;

@restspec(method=HTTPMethod.GET, path="/v1/sandboxes")
def get_sandboxes(asked: Request) -> Response;

@restspec(method=HTTPMethod.POST, path="/v1/sandboxes/{name}/extend")
def extend_sandbox(asked: Request, name: str) -> Response;

@restspec(method=HTTPMethod.DELETE, path="/v1/sandboxes/{name}")
def delete_sandbox(asked: Request, name: str) -> Response;

@restspec(method=HTTPMethod.GET, path="/v1/host")
def get_host(asked: Request) -> Response;
