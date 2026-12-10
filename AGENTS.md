# AGENTS.md

## Rules

- Godot 4 以降の構文・API で実装する。Godot 3 の構文は使わない。
  - 例: `@export` / `@onready`（`export` / `onready` 不可）、`super()`、`signal.connect(callable)`、`await`（`yield` 不可）、`CharacterBody2D` + `velocity`（`KinematicBody2D` 不可）
- GDScript は型ヒントを付ける。
