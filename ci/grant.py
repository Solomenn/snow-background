# 测试用：在 GitHub 的 Mac 机器上直接往系统权限数据库里写记录，
# 给 Snow 和测试工具 dclick 打开"辅助功能""模拟鼠标""录屏"三项权限（需要 sudo）
# 用法：sudo python3 ci/grant.py 仓库根目录的绝对路径
import os
import sqlite3
import sys
import time

root = sys.argv[1]
clients = [
    "com.solomenn.snow",
    f"{root}/app/build/Snow.app/Contents/MacOS/Snow",
    f"{root}/dclick",
    "/bin/bash",
    "/bin/sh",
    "/usr/sbin/screencapture",
    "/usr/local/opt/runner/provisioner/provisioner",
    "/opt/hca/hosted-compute-agent",
]
services = ["kTCCServiceAccessibility", "kTCCServicePostEvent", "kTCCServiceScreenCapture"]
dbs = [
    "/Library/Application Support/com.apple.TCC/TCC.db",
    os.path.expanduser(f"~{os.environ.get('SUDO_USER', 'runner')}/Library/Application Support/com.apple.TCC/TCC.db"),
]

for db in dbs:
    if not os.path.exists(db):
        print("missing", db)
        continue
    con = sqlite3.connect(db)
    cols = [r[1] for r in con.execute("PRAGMA table_info(access)")]
    for svc in services:
        for c in clients:
            values = {
                "service": svc, "client": c, "client_type": 1 if c.startswith("/") else 0,
                "auth_value": 2, "auth_reason": 4, "auth_version": 1, "csreq": None, "policy_id": None,
                "indirect_object_identifier_type": 0, "indirect_object_identifier": "UNUSED",
                "indirect_object_code_identity": None, "flags": 0, "last_modified": int(time.time()),
                "pid": None, "pid_version": None, "boot_uuid": "UNUSED", "last_reminded": 0,
            }
            use = [k for k in cols if k in values]
            sql = f"INSERT OR REPLACE INTO access ({','.join(use)}) VALUES ({','.join('?' * len(use))})"
            try:
                con.execute(sql, [values[k] for k in use])
            except Exception as e:
                print("fail", svc, c, e)
    con.commit()
    con.close()
print("granted")
