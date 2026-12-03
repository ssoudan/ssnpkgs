#!@python3@
"""Self-hosted Perfetto UI and Trace Processor HTTP RPC server launcher."""

import argparse
import functools
import http.server
import os
import shutil
import signal
import socket
import subprocess
import sys
import time
import urllib.parse
import webbrowser

VERSION = "@version@"
UI_DIR = "@uiDir@"
TRACE_PROCESSOR_SHELL = "@traceProcessorShell@"


class PerfettoHTTPServer(http.server.ThreadingHTTPServer):
    """Threaded HTTP server with address reuse and optional local trace route."""

    allow_reuse_address = True
    daemon_threads = True

    def __init__(self, server_address, handler_class, trace_path=None, trace_route=None):
        if ":" in server_address[0]:
            self.address_family = socket.AF_INET6
        self.trace_path = trace_path
        self.trace_route = trace_route
        super().__init__(server_address, handler_class)


class PerfettoUIHandler(http.server.SimpleHTTPRequestHandler):
    """Static file handler with explicit MIME types for Perfetto UI assets."""

    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".js": "text/javascript",
        ".mjs": "text/javascript",
        ".json": "application/json",
        ".woff2": "font/woff2",
        ".svg": "image/svg+xml",
    }

    def _serve_local_trace(self, send_body: bool) -> bool:
        """Serve the configured trace file when requested in --no-rpc mode."""
        if not self.server.trace_route or not self.server.trace_path:
            return False
        req_path = urllib.parse.unquote(urllib.parse.urlsplit(self.path).path)
        if req_path != self.server.trace_route:
            return False

        size = os.path.getsize(self.server.trace_path)
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(size))
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        if send_body:
            with open(self.server.trace_path, "rb") as fh:
                shutil.copyfileobj(fh, self.wfile)
        return True

    def do_GET(self):
        if self._serve_local_trace(send_body=True):
            return
        super().do_GET()

    def do_HEAD(self):
        if self._serve_local_trace(send_body=False):
            return
        super().do_HEAD()


def format_display_host(host: str) -> str:
    """Return a browser-usable hostname for a bind address."""
    if host in ("0.0.0.0", "::", ""):
        return "localhost"
    if ":" in host and not host.startswith("["):
        return f"[{host}]"
    return host


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="perfetto-ui",
        description="Serve the self-hosted Perfetto UI and optional native Trace Processor RPC server.",
    )
    parser.add_argument(
        "trace_file",
        nargs="?",
        help="Optional trace file to load on startup",
    )
    parser.add_argument(
        "--host",
        default="127.0.0.1",
        help="UI HTTP server bind address (default: 127.0.0.1)",
    )
    parser.add_argument(
        "--port",
        type=int,
        default=10000,
        help="UI HTTP server port, or 0 for an ephemeral port (default: 10000)",
    )
    parser.add_argument(
        "--rpc-host",
        default="127.0.0.1",
        help="trace_processor_shell HTTP bind address (default: 127.0.0.1)",
    )
    parser.add_argument(
        "--rpc-port",
        type=int,
        default=9001,
        help="trace_processor_shell HTTP port (default: 9001)",
    )
    parser.add_argument(
        "--no-rpc",
        action="store_true",
        help="Serve the static UI only (in-browser WASM mode without trace_processor_shell)",
    )
    parser.add_argument(
        "--cors-origin",
        action="append",
        default=[],
        help="Additional CORS origin to allow on trace_processor_shell (repeatable)",
    )
    parser.add_argument(
        "--open",
        action="store_true",
        help="Open the Perfetto UI URL in the default browser",
    )
    parser.add_argument(
        "--print-ui-dir",
        action="store_true",
        help="Print the path to the packaged Perfetto UI assets and exit",
    )
    parser.add_argument(
        "--version",
        action="version",
        version=f"perfetto-ui {VERSION}",
    )
    return parser.parse_args()


def start_rpc_server(args: argparse.Namespace, actual_port: int, display_host: str, trace_path: str | None) -> subprocess.Popen:
    """Start trace_processor_shell in HTTP RPC server mode and verify it stays up."""
    cors_origins = list(
        dict.fromkeys(
            [
                f"http://localhost:{actual_port}",
                f"http://127.0.0.1:{actual_port}",
                f"http://{display_host}:{actual_port}",
                *args.cors_origin,
            ]
        )
    )
    cmd = [
        TRACE_PROCESSOR_SHELL,
        "server",
        "http",
        "--ip-address",
        args.rpc_host,
        "--port",
        str(args.rpc_port),
        "--additional-cors-origins",
        ",".join(cors_origins),
    ]
    if trace_path is not None:
        cmd.append(trace_path)

    proc = subprocess.Popen(cmd)
    deadline = time.monotonic() + 0.3
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            return proc
        time.sleep(0.05)
    return proc


def main() -> int:
    args = parse_args()

    if args.print_ui_dir:
        print(UI_DIR)
        return 0

    trace_path = None
    if args.trace_file is not None:
        trace_path = os.path.abspath(args.trace_file)
        if not os.path.isfile(trace_path):
            print(f"perfetto-ui: trace file not found: {args.trace_file}", file=sys.stderr)
            return 1

    trace_route = None
    if args.no_rpc and trace_path is not None:
        trace_route = "/__trace__/" + os.path.basename(trace_path)

    handler = functools.partial(PerfettoUIHandler, directory=UI_DIR)
    httpd = PerfettoHTTPServer(
        (args.host, args.port),
        handler,
        trace_path=trace_path if args.no_rpc else None,
        trace_route=trace_route,
    )

    actual_port = httpd.server_address[1]
    display_host = format_display_host(args.host)
    base_url = f"http://{display_host}:{actual_port}"

    rpc_proc = None
    if not args.no_rpc:
        rpc_proc = start_rpc_server(args, actual_port, display_host, trace_path)
        if rpc_proc.poll() is not None:
            print(
                f"perfetto-ui: trace_processor_shell exited unexpectedly with code {rpc_proc.returncode}",
                file=sys.stderr,
            )
            httpd.server_close()
            return rpc_proc.returncode or 1

    if args.no_rpc and trace_path is not None:
        trace_url = f"{base_url}/__trace__/{urllib.parse.quote(os.path.basename(trace_path))}"
        open_url = f"{base_url}/#!/?url={urllib.parse.quote(trace_url, safe='')}"
    elif not args.no_rpc and args.rpc_port != 9001:
        open_url = f"{base_url}/#!/?rpc_port={args.rpc_port}"
    else:
        open_url = base_url

    bound_host = format_display_host(args.host) if args.host not in ("0.0.0.0", "::", "") else args.host
    print(f"Perfetto UI: {open_url} (bound to {bound_host}:{actual_port})", flush=True)
    if args.no_rpc:
        print("Trace Processor RPC: disabled (in-browser WASM mode)", flush=True)
    else:
        print(f"Trace Processor RPC: http://{args.rpc_host}:{args.rpc_port}", flush=True)

    if args.open:
        webbrowser.open_new_tab(open_url)

    def _handle_sigterm(_signum, _frame):
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, _handle_sigterm)

    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()
        if rpc_proc is not None and rpc_proc.poll() is None:
            rpc_proc.terminate()
            try:
                rpc_proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                rpc_proc.kill()
                rpc_proc.wait()

    return 0


if __name__ == "__main__":
    sys.exit(main())
