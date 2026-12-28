#!/usr/bin/env python3
"""Fake Live Client Data API for testing LoLClip without playing a match.

    python3 Scripts/mock-game.py            # serves a 30 s "match" on http://127.0.0.1:2998
    LOLCLIP_API=http://127.0.0.1:2998 lolclip --pre 4 --post 3

The match has a double kill, an unrelated kill, a death, then GameEnd.
"""
import json
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

START = time.time()
ME = "Player"
EVENTS = [  # (seconds after start, name, fields)
    (0, "GameStart", {}),
    (6, "ChampionKill", {"KillerName": ME, "VictimName": "Foe1", "Assisters": []}),
    (8, "ChampionKill", {"KillerName": ME, "VictimName": "Foe2", "Assisters": []}),
    (8, "Multikill", {"KillerName": ME, "KillStreak": 2}),
    (12, "ChampionKill", {"KillerName": "Ally1", "VictimName": "Foe3", "Assisters": ["Ally2"]}),
    (20, "ChampionKill", {"KillerName": "Foe1", "VictimName": ME, "Assisters": []}),
    (27, "GameEnd", {"Result": "Win"}),
]


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        elapsed = time.time() - START
        events = [dict(EventID=i, EventName=name, EventTime=100.0 + t, **fields)
                  for i, (t, name, fields) in enumerate(EVENTS) if t <= elapsed]
        body = json.dumps({
            "activePlayer": {"riotId": ME + "#TEST", "riotIdGameName": ME, "summonerName": ME + "#TEST"},
            "allPlayers": [{"championName": "Miss Fortune", "riotIdGameName": ME, "summonerName": ME + "#TEST"}],
            "events": {"Events": events},
            "gameData": {"gameTime": 100.0 + elapsed, "gameMode": "CLASSIC"},
        }).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(body)


HTTPServer(("127.0.0.1", 2998), Handler).serve_forever()
