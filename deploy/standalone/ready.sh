#!/bin/sh
exec curl --fail --silent --show-error --max-time 2 "http://127.0.0.1:${STARLIFT_PORT:-80}/health"
