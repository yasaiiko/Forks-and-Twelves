"""Prints the map scripts of an exported level in readable form (reverse-engineering aid).

Usage: python tools/dump_scripts.py <level.json> [--op EV_NAME] [--tile ROW,COL]
"""
import argparse
import json
import sys
from collections import Counter

def main():
    sys.stdout.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(description="Prints map scripts of one exported level in a human-readable form.")
    parser.add_argument("level_json", help="Path to the level.json file")
    parser.add_argument("--op", help="Filter events by command name")
    parser.add_argument("--tile", help="Filter events by tile (ROW,COL)")
    args = parser.parse_args()

    with open(args.level_json, "r", encoding="utf-8") as f:
        data = json.load(f)

    events = sorted(data["events"], key=lambda x: (x["row"], x["col"]))
    commands = data["commands"]
    strings = data.get("strings", [])

    filtered_events = events
    if args.op:
        filtered_events = [e for e in events if any(c["name"] == args.op for c in commands[e["start"]:e["start"] + e["count"]])]
    if args.tile:
        row, col = map(int, args.tile.split(","))
        filtered_events = [e for e in events if e["row"] == row and e["col"] == col]

    opcode_counts = Counter()
    for event in filtered_events:
        print(f"== tile ({event['row']}, {event['col']})  event {event['id']}  commands {event['start']}..{event['start'] + event['count'] - 1}  flag {event['flags']}")
        for i, cmd in enumerate(commands[event["start"]:event["start"] + event["count"]]):
            opcode_counts[cmd["name"]] += 1
            name = cmd["name"] if cmd["name"] else "?"
            args_str = " ".join(f"{arg:02x}" for arg in cmd["args"])
            text = ""
            if name in ["EV_MESSAGE", "EV_FORCEMESSAGE", "EV_NOTE"]:
                text = strings[cmd["args"][0]] if 0 <= cmd["args"][0] < len(strings) else "<bad string index>"
            elif name == "EV_DIALOG":
                text = strings[cmd["args"][2]] if 0 <= cmd["args"][2] < len(strings) else "<bad string index>"
            text = text.replace("\n", " ")[:60]
            print(f"  {event['start'] + i:5d}  {cmd['op']:3d}  {name:<22s}  {args_str}  {text}")

    opcode_summary = ", ".join(f"{name}={count}" for name, count in opcode_counts.most_common(12))
    print(f"{len(filtered_events)} events, {sum(opcode_counts.values())} commands, opcode histogram: {opcode_summary}")

if __name__ == "__main__":
    main()
