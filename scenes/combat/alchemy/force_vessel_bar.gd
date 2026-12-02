extends Control
## 自定义绘制的四力炼金法池比例槽：直观显示 G / E / S / W 占比与阈值（100）就绪线。

var forces: Dictionary = {"G": 0.0, "E": 0.0, "S": 0.0, "W": 0.0}
var total_force: float = 0.0
var threshold: float = 100.0


func update_values(new_forces: Dictionary, total: float, thresh: float) -> void:
	forces = new_forces.duplicate()
	total_force = total
	threshold = maxf(thresh, 1.0)
	queue_redraw()


func _draw() -> void:
	var s := size
	if s.x <= 4.0 or s.y <= 4.0:
		return

	# 槽位底色
	draw_rect(Rect2(Vector2.ZERO, s), Color(0.05, 0.055, 0.09, 0.92))

	var fill_ratio := clampf(total_force / threshold, 0.0, 1.0)
	var filled_width := s.x * fill_ratio
	var cursor_x := 0.0

	if total_force > 0.01:
		for elem in AlchemyResolver.ELEMENTS:
			var val := float(forces.get(elem, 0.0))
			if val <= 0.01:
				continue
			var seg_w := filled_width * (val / total_force)
			var col: Color = AlchemyResolver.ELEMENT_META[elem]["color"]
			draw_rect(Rect2(cursor_x, 2.0, seg_w, s.y - 4.0), col)
			cursor_x += seg_w

	# 外框：达到阈值时亮金色边框
	var ready := total_force >= threshold
	var border_col := Color(1.0, 0.88, 0.45, 1.0) if ready else Color(0.45, 0.48, 0.62, 0.85)
	draw_rect(Rect2(Vector2.ZERO, s), border_col, false, 2.5 if ready else 1.5)
