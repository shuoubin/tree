#!/usr/bin/env python3
"""Seed demo/screenshot data into the separate test database shuzhi_test.

Usage:
  scripts/db_up.sh
  python3 scripts/make_demo.py
  open -n dist/树枝.app --args --db-name shuzhi_test

This script refuses to write to the real user database "shuzhi".
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import shutil
import subprocess
import time
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def docker_binary() -> str:
    for candidate in ("/usr/local/bin/docker", "/opt/homebrew/bin/docker"):
        if Path(candidate).is_file():
            return candidate
    found = shutil.which("docker")
    if found:
        return found
    raise SystemExit("docker not found; please start Docker Desktop and run scripts/db_up.sh")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--database", default="shuzhi_test")
    parser.add_argument("--container", default="shuzhi-postgres")
    args = parser.parse_args()

    if args.database != "shuzhi_test":
        raise SystemExit("Refusing to seed a non-test database. Demo data is only written to shuzhi_test.")

    now = time.time()
    current = dt.datetime.fromtimestamp(now)
    day_start = current.replace(hour=0, minute=0, second=0, microsecond=0)

    t1, t2, t3, t4, t5 = (str(uuid.uuid4()) for _ in range(5))
    created = now - 86400 * 6

    tasks = [
        {"id": t1, "title": "读完《设计中的设计》第三章", "estimatedPomodoros": 5,
         "completedPomodoros": 4, "isCompleted": False, "createdAt": created,
         "minutesPerBranch": 30},
        {"id": t2, "title": "整理线性代数笔记", "estimatedPomodoros": 4,
         "completedPomodoros": 3, "isCompleted": False, "createdAt": created + 60,
         "minutesPerBranch": 25},
        {"id": t3, "title": "写周报的提纲", "estimatedPomodoros": 3,
         "completedPomodoros": 2, "isCompleted": False, "createdAt": created + 120,
         "minutesPerBranch": 20},
        {"id": t4, "title": "背 30 个英语单词", "estimatedPomodoros": 1,
         "completedPomodoros": 1, "isCompleted": True, "createdAt": created + 180,
         "completedAt": now - 86400, "minutesPerBranch": 15},
        {"id": t5, "title": "复盘今天的实验数据", "estimatedPomodoros": 2,
         "completedPomodoros": 0, "isCompleted": False, "createdAt": created + 240,
         "minutesPerBranch": 40},
    ]

    records = []

    def add_record(title: str, task_id: str, ended_at: float, actual: int,
                   planned: int = 1500, completed: bool = True) -> None:
        records.append({
            "id": str(uuid.uuid4()),
            "taskID": task_id,
            "taskTitle": title,
            "startedAt": ended_at - actual,
            "endedAt": ended_at,
            "plannedSeconds": planned,
            "actualSeconds": actual,
            "completed": completed,
        })

    def at(day_offset: int, hour: int, minute: int) -> float:
        day = day_start - dt.timedelta(days=day_offset)
        return (day.replace(hour=hour, minute=minute, second=0, microsecond=0)
                - dt.timedelta(seconds=0)).timestamp()

    # Today: fit the records into the elapsed part of the day.
    available = max(3600.0, now - day_start.timestamp())
    span = min(5400.0, available * 0.75)
    end_a = now - 120
    end_b = max(day_start.timestamp() + 240, end_a - span * 0.55)
    end_c = max(day_start.timestamp() + 120, end_b - span * 0.40)
    add_record(tasks[0]["title"], t1, end_a, 1500, 1500, True)
    add_record(tasks[1]["title"], t2, end_b, 900, 1500, False)
    add_record(tasks[1]["title"], t2, end_c, 1500, 1500, True)

    # Earlier days for a calm 7-day rhythm.
    add_record(tasks[0]["title"], t1, at(1, 9, 30), 1500)
    add_record(tasks[1]["title"], t2, at(1, 11, 10), 1500)
    add_record(tasks[3]["title"], t4, at(1, 15, 20), 1500)
    add_record(tasks[0]["title"], t1, at(2, 10, 0), 1500)
    add_record(tasks[2]["title"], t3, at(2, 14, 40), 1500)
    add_record(tasks[1]["title"], t2, at(3, 20, 0), 1500)
    add_record(tasks[0]["title"], t1, at(5, 9, 30), 1500)
    add_record(tasks[2]["title"], t3, at(5, 11, 20), 1500)

    total = 30 * 60
    remaining = 900
    data = {
        "schemaVersion": 1,
        "tasks": tasks,
        "records": records,
        "settings": {
            "focusMinutes": 25,
            "shortBreakMinutes": 5,
            "longBreakMinutes": 15,
            "longBreakEvery": 4,
            "autoStartBreak": False,
            "soundEnabled": True,
            "showTimerInMenuBar": True,
            "showTaskInMenuBar": True,
            "showTodayInMenuBar": True,
            "showDockIcon": True,
            "showTopTabWhenMenuBarFull": True,
        },
        "timer": {
            "phase": "focus",
            "taskID": t1,
            "taskTitle": tasks[0]["title"],
            "totalSeconds": total,
            "remainingSeconds": remaining,
            "endDate": now + remaining,
            "focusStartedAt": now - (total - remaining),
            "cycleCount": 1,
            "breakReady": False,
        },
        "selectedTaskID": t1,
    }

    payload = json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace("'", "''")
    schema = (ROOT / "docker" / "schema.sql").read_text()
    sql = schema + "\n" + f"""
INSERT INTO tree_state (id, payload, updated_at)
VALUES (1, '{payload}'::jsonb, now())
ON CONFLICT (id) DO UPDATE
SET payload = EXCLUDED.payload, updated_at = now();
"""

    cmd = [
        docker_binary(), "exec", "-i", args.container, "psql",
        "-X", "-q", "-v", "ON_ERROR_STOP=1", "-U", "shuzhi", "-d", args.database
    ]
    result = subprocess.run(cmd, input=sql, text=True, capture_output=True)
    if result.returncode != 0:
        raise SystemExit(f"Failed to seed {args.database}:\n{result.stderr.strip()}")
    print(f"Seeded demo data into {args.database} (the user database shuzhi was not touched).")
    print("Launch demo with:")
    print("  open -n dist/树枝.app --args --db-name shuzhi_test")


if __name__ == "__main__":
    main()
