extends Node

@onready var stage_root: Node = $StageRoot
@onready var fade_rect: ColorRect = $TransitionLayer/FadeRect
@onready var transition_label: Label = $TransitionLayer/FadeRect/TransitionLabel


func _ready() -> void:
	SceneRouter.register_host(stage_root, fade_rect, transition_label)
	call_deferred("_boot_title")


func _boot_title() -> void:
	SceneRouter.show_title_screen()
