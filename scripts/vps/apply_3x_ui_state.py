import json
import sqlite3
import sys

def main():
    if len(sys.argv) < 3:
        print("Usage: apply_3x_ui_state.py <db_path> <manifest_json>")
        sys.exit(1)

    db_path = sys.argv[1]
    manifest = json.loads(sys.argv[2])

    conn = sqlite3.connect(db_path)
    cur = conn.cursor()

    # Wait for DB to be initialized by the panel
    # We might need to wait for tables to exist, but the caller should handle it.
    
    # 1. Ensure user exists
    user_row = cur.execute("select id from users order by id limit 1").fetchone()
    if user_row:
        user_id = user_row[0]
        cur.execute("update users set username=?, password=? where id=?", (manifest["panel"]["username"], manifest["panel"]["password"] if "password" in manifest["panel"] else "admin", user_id))
    else:
        user_id = 1
        password = manifest["panel"]["password"] if "password" in manifest["panel"] else "admin"
        cur.execute("insert into users (id, username, password) values (?, ?, ?)", (user_id, manifest["panel"]["username"], password))

    # 2. Update panel settings by inserting/updating into settings table
    # setting key-values: xuiPort, webBasePath, listenIP
    settings = {
        "webBasePath": manifest["panel"]["base_path"],
        "listenIP": manifest["panel"]["listen_ip"],
        "xuiPort": str(manifest["panel"]["port"])
    }
    
    for key, val in settings.items():
        row = cur.execute("select id from settings where key=?", (key,)).fetchone()
        if row:
            cur.execute("update settings set value=? where key=?", (val, key))
        else:
            cur.execute("insert into settings (key, value) values (?, ?)", (key, val))

    # 3. Insert/update inbounds
    insert_sql = """
    insert into inbounds (
      user_id, up, down, total, remark, enable, expiry_time,
      listen, port, protocol, settings, stream_settings, tag, sniffing, allocate
    ) values (1, 0, 0, 0, ?, 1, 0, '', ?, ?, ?, ?, ?, ?, '{}')
    """
    for inbound in manifest["inbounds"]:
        cur.execute("delete from inbounds where remark = ? or port = ?", (inbound["remark"], inbound["port"]))
        tag = f"inbound-{inbound['port']}"
        cur.execute(
            insert_sql,
            (
                inbound["remark"],
                inbound["port"],
                inbound["protocol"],
                json.dumps(inbound["settings"], ensure_ascii=True),
                json.dumps(inbound["stream_settings"], ensure_ascii=True),
                tag,
                json.dumps(inbound["sniffing"], ensure_ascii=True),
            ),
        )

    conn.commit()
    conn.close()

if __name__ == "__main__":
    main()
