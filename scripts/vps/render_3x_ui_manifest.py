import json
import os
import time
import urllib.parse
from pathlib import Path

def truthy(value: str) -> bool:
    return value.lower() == "true"

def build_reality_settings():
    return {
        "show": False,
        "target": os.environ["REALITY_DEST"],
        "xver": 0,
        "serverNames": [os.environ["REALITY_SERVER_NAME"]],
        "privateKey": os.environ["REALITY_PRIVATE_KEY"],
        "minClientVer": "",
        "maxClientVer": "",
        "maxTimeDiff": 0,
        "shortIds": [os.environ["REALITY_SHORT_ID"]],
        "settings": {
            "publicKey": os.environ["REALITY_PUBLIC_KEY"],
            "fingerprint": os.environ["CLIENT_FINGERPRINT"],
            "serverName": os.environ["REALITY_SERVER_NAME"],
            "spiderX": "/",
        },
    }

def build_sniffing():
    return {
        "enabled": False,
        "destOverride": ["http", "tls", "quic", "fakedns"],
        "metadataOnly": False,
        "routeOnly": False,
    }

def build_client(uuid_value: str, email: str, flow: str):
    now_ms = int(time.time() * 1000)
    return {
        "comment": "",
        "created_at": now_ms,
        "email": email,
        "enable": True,
        "expiryTime": 0,
        "flow": flow,
        "id": uuid_value,
        "limitIp": 0,
        "reset": 0,
        "subId": uuid_value.replace("-", "")[:16],
        "tgId": 0,
        "totalGB": 0,
        "updated_at": now_ms,
    }

def build_settings(client: dict):
    return {
        "clients": [client],
        "decryption": "none",
        "encryption": "none",
    }

def build_link(host: str, port: int, uuid_value: str, remark: str, transport: str, flow: str, path: str = ""):
    query = {
        "encryption": "none",
        "security": "reality",
        "sni": os.environ["REALITY_SERVER_NAME"],
        "fp": os.environ["CLIENT_FINGERPRINT"],
        "pbk": os.environ["REALITY_PUBLIC_KEY"],
        "sid": os.environ["REALITY_SHORT_ID"],
        "spx": "/",
        "type": transport,
    }
    if flow:
        query["flow"] = flow
    if transport == "tcp":
        query["headerType"] = "none"
    if transport == "xhttp":
        query["path"] = path
        query["mode"] = os.environ["XHTTP_MODE"]
    encoded = urllib.parse.urlencode(query, quote_via=urllib.parse.quote)
    return f"vless://{uuid_value}@{host}:{port}?{encoded}#{urllib.parse.quote(remark)}"

def main():
    defaults_path = Path(__file__).parent / "nodes.defaults.json"
    with defaults_path.open() as f:
        defaults = json.load(f)

    reality_settings = build_reality_settings()
    sniffing = build_sniffing()
    server_host = os.environ["SERVER_HOST"]

    inbounds = []
    links = {}
    ufw_allow_tcp = [22]

    for inbound_default in defaults["inbounds"]:
        remark = inbound_default["remark"].format(**os.environ)
        port = int(inbound_default["port"].format(**os.environ))
        
        if inbound_default["settings_type"] == "vless" and inbound_default["stream_settings_type"] == "tcp_reality":
            inbound = {
                "remark": remark,
                "port": port,
                "protocol": "vless",
                "settings": build_settings(build_client(os.environ["MAIN_UUID"], os.environ["MAIN_EMAIL"], os.environ["MAIN_FLOW"])),
                "stream_settings": {
                    "network": "tcp",
                    "security": "reality",
                    "externalProxy": [],
                    "tcpSettings": {"acceptProxyProtocol": False, "header": {"type": "none"}},
                    "realitySettings": reality_settings,
                },
                "sniffing": sniffing,
            }
            inbounds.append(inbound)
            links[remark] = build_link(server_host, port, os.environ["MAIN_UUID"], remark, "tcp", os.environ["MAIN_FLOW"])
            ufw_allow_tcp.append(port)
            
        elif inbound_default["settings_type"] == "vless_xhttp" and inbound_default["stream_settings_type"] == "xhttp_reality":
            if truthy(os.environ["ENABLE_XHTTP"]):
                inbound = {
                    "remark": remark,
                    "port": port,
                    "protocol": "vless",
                    "settings": build_settings(build_client(os.environ["XHTTP_UUID"], os.environ["XHTTP_EMAIL"], "")),
                    "stream_settings": {
                        "network": "xhttp",
                        "security": "reality",
                        "externalProxy": [],
                        "realitySettings": reality_settings,
                        "xhttpSettings": {"path": os.environ["XHTTP_PATH"], "host": "", "mode": os.environ["XHTTP_MODE"]},
                    },
                    "sniffing": sniffing,
                }
                inbounds.append(inbound)
                links[remark] = build_link(server_host, port, os.environ["XHTTP_UUID"], remark, "xhttp", "", os.environ["XHTTP_PATH"])
                ufw_allow_tcp.append(port)

    payload = {
        "server_host": server_host,
        "panel": {
            "listen_ip": os.environ.get("PANEL_LISTEN_IP", defaults["panel"]["listen_ip"]),
            "port": int(os.environ["PANEL_PORT"]),
            "base_path": f"/{os.environ.get('PANEL_BASE_PATH', defaults['panel']['base_path']).strip('/')}/",
            "username": os.environ["PANEL_USERNAME"],
            "password": os.environ["PANEL_PASSWORD"],
        },
        "ufw_allow_tcp": sorted(set(ufw_allow_tcp)),
        "ufw_allow_udp": [],
        "inbounds": inbounds,
        "links": links,
    }
    
    print(json.dumps(payload, ensure_ascii=True, indent=2))

if __name__ == "__main__":
    main()
