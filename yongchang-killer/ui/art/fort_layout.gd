extends RefCounted

## Calibrated to author markup e2670aaa (1711x969), not uniform row spacing.
## Centers use the same 1192x669 map aspect-cover transform as the visible art.
const ROWS := [
	[Vector2(114.031, 66.873), Vector2(216.001, 66.873), Vector2(302.225, 66.873), Vector2(379.452, 66.873), Vector2(463.427, 66.873), Vector2(553.401, 66.873), Vector2(633.627, 66.873), Vector2(702.606, 66.873), Vector2(777.584, 66.873), Vector2(867.558, 66.873), Vector2(950.783, 66.873), Vector2(1029.51, 66.873), Vector2(1110.486, 66.873), Vector2(1213.205, 66.873)],
	[Vector2(114.031, 119.628), Vector2(210.002, 114.427), Vector2(302.225, 119.628), Vector2(379.452, 119.628), Vector2(463.427, 128.545), Vector2(553.401, 119.628), Vector2(633.627, 119.628), Vector2(702.606, 119.628), Vector2(777.584, 119.628), Vector2(867.558, 119.628), Vector2(950.783, 119.628), Vector2(1029.51, 119.628), Vector2(1110.486, 119.628), Vector2(1213.205, 119.628)],
	[Vector2(114.031, 172.384), Vector2(214.501, 164.954), Vector2(302.225, 172.384), Vector2(379.452, 172.384), Vector2(463.427, 178.328), Vector2(554.9, 170.898), Vector2(633.627, 172.384), Vector2(702.606, 172.384), Vector2(777.584, 172.384), Vector2(867.558, 172.384), Vector2(950.783, 172.384), Vector2(1029.51, 172.384), Vector2(1110.486, 172.384), Vector2(1213.205, 172.384)],
	[Vector2(114.031, 237.028), Vector2(218.25, 217.709), Vector2(302.225, 219.938), Vector2(378.702, 219.195), Vector2(463.427, 228.111), Vector2(557.899, 225.882), Vector2(633.627, 222.91), Vector2(702.606, 222.91), Vector2(777.584, 208.05), Vector2(866.808, 208.05), Vector2(945.534, 208.05), Vector2(1023.511, 208.05), Vector2(1106.737, 208.05), Vector2(1213.205, 208.05)],
	[Vector2(114.031, 289.783), Vector2(204.004, 289.783), Vector2(302.225, 289.783), Vector2(378.702, 283.096), Vector2(463.427, 299.443), Vector2(548.902, 289.04), Vector2(633.627, 289.783), Vector2(702.606, 289.783), Vector2(777.584, 249.659), Vector2(865.308, 245.201), Vector2(950.783, 289.783), Vector2(1029.51, 289.783), Vector2(1110.486, 289.783), Vector2(1213.205, 289.783)],
	[Vector2(126.777, 343.282), Vector2(216.75, 345.511), Vector2(302.225, 359.628), Vector2(384.701, 332.136), Vector2(463.427, 352.941), Vector2(560.149, 346.254), Vector2(633.627, 346.997), Vector2(702.606, 346.997), Vector2(777.584, 297.214), Vector2(869.057, 295.728), Vector2(950.783, 346.997), Vector2(1029.51, 346.997), Vector2(1110.486, 346.997), Vector2(1213.205, 346.997)],
	[Vector2(114.031, 408.669), Vector2(221.999, 404.954), Vector2(302.225, 421.3), Vector2(380.952, 421.3), Vector2(463.427, 421.3), Vector2(559.399, 393.065), Vector2(630.628, 390.836), Vector2(698.858, 391.579), Vector2(777.584, 346.254), Vector2(858.56, 338.824), Vector2(950.783, 408.669), Vector2(1029.51, 408.669), Vector2(1110.486, 408.669), Vector2(1213.205, 408.669)],
	[Vector2(114.031, 473.313), Vector2(227.247, 462.91), Vector2(301.475, 466.625), Vector2(378.702, 473.313), Vector2(463.427, 473.313), Vector2(539.155, 473.313), Vector2(621.63, 473.313), Vector2(702.606, 473.313), Vector2(777.584, 473.313), Vector2(869.057, 460.681), Vector2(947.034, 453.994), Vector2(1020.512, 460.681), Vector2(1110.486, 473.313), Vector2(1213.205, 473.313)],
	[Vector2(114.031, 532.012), Vector2(216.001, 532.012), Vector2(294.727, 513.437), Vector2(374.204, 524.582), Vector2(463.427, 532.012), Vector2(553.401, 532.012), Vector2(632.877, 532.012), Vector2(702.606, 532.012), Vector2(777.584, 532.012), Vector2(866.058, 532.012), Vector2(956.781, 532.012), Vector2(1027.26, 532.012), Vector2(1111.235, 532.012), Vector2(1213.205, 532.012)],
	[Vector2(114.031, 585.511), Vector2(216.001, 585.511), Vector2(302.975, 558.762), Vector2(374.204, 559.505), Vector2(463.427, 585.511), Vector2(553.401, 580.31), Vector2(644.124, 570.65), Vector2(707.855, 566.935), Vector2(777.584, 585.511), Vector2(863.809, 585.511), Vector2(947.034, 585.511), Vector2(1026.51, 585.511), Vector2(1105.987, 585.511), Vector2(1213.205, 585.511)],
	[Vector2(114.031, 640.495), Vector2(216.001, 640.495), Vector2(302.225, 640.495), Vector2(379.452, 640.495), Vector2(463.427, 640.495), Vector2(573.645, 640.495), Vector2(640.375, 640.495), Vector2(704.106, 640.495), Vector2(777.584, 640.495), Vector2(867.558, 640.495), Vector2(947.034, 640.495), Vector2(1033.258, 640.495), Vector2(1112.735, 640.495), Vector2(1213.205, 640.495)],
]

## Roadside wall edges; local high platforms use fort_platforms.gd independently.
const CORNERS := {
	# Road divisions keep horizontal seams along the platform wall. High tiles
	# now divide their own footprint independently in fort_platforms.gd.
	Vector2i(8, 4): Vector2(739.0, 224.933),
	Vector2i(8, 5): Vector2(739.0, 271.211),
	Vector2i(8, 6): Vector2(739.0, 316.413),
	Vector2i(8, 7): Vector2(739.0, 430.493),
	Vector2i(8, 8): Vector2(739.0, 482.152),
	Vector2i(9, 4): Vector2(812.197, 224.933),
	Vector2i(10, 4): Vector2(895.067, 224.933),
	Vector2i(9, 5): Vector2(814.350, 271.211),
	Vector2i(10, 5): Vector2(896.143, 271.211),
	Vector2i(9, 6): Vector2(816.502, 316.413),
	Vector2i(10, 6): Vector2(897.220, 316.413),
	Vector2i(9, 7): Vector2(821.883, 430.493),
	Vector2i(10, 7): Vector2(900.448, 430.493),
	Vector2i(11, 7): Vector2(981.166, 430.493),
	Vector2i(12, 7): Vector2(1064.036, 430.493),
	Vector2i(9, 8): Vector2(824.036, 482.152),
	Vector2i(10, 8): Vector2(903.677, 482.152),
	Vector2i(11, 8): Vector2(984.395, 482.152),
	Vector2i(12, 8): Vector2(1064.036, 482.152),
}

const CORNER_Y_OFFSETS := {}
