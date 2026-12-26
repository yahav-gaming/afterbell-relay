# Afterbell relay

The meeting point of the multiplayer mode of the game Afterbell. Players' computers connect
out to this small program over a WebSocket, and it passes their messages on, so that friends
in different homes can play together with a room code.

It knows nothing about the game and keeps nothing: only which players are in which room,
while they are connected. When the player who opened a room leaves, the room is gone.

- `mp_relay_server.gd` - the program (a copy of the same file in the game's project)
- `relay_main.gd` - starts it alone, with Godot in headless mode
- `Dockerfile`, `render.yaml` - for hosting it
