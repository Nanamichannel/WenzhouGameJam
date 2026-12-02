extends RefCounted

## Identity follows the author's circled portrait sheet, including corrected B26.
const BASE := {
	"B01":"B01", "B02":"B02", "B03":"B03", "B04":"B04", "B05":"B05", "B06":"B06", "B07":"B07", "B08":"B08",
	"B09":"B01", "B10":"B01", "B11":"B02", "B12":"B02", "B13":"B03", "B14":"B07", "B15":"B04", "B16":"B08",
	"B17":"B06", "B18":"B05", "B19":"B06", "B20":"B05", "B21":"B04", "B22":"B03", "B23":"B06", "B24":"B02",
	"B25":"B03", "B26":"B07", "B27":"B06", "B28":"B05", "B29":"B01", "B30":"B01", "B31":"B06", "B32":"B05",
}
const GROUND_BASES := ["B02","B03","B04","B06","B08"]
const HIGH_IDS := ["B01","B05","B07","B09","B10","B14","B18","B20","B26","B28","B29","B30","B32"]

static func ground(id: String) -> bool:
	return BASE.get(id,"") in GROUND_BASES

static func diameter(id: String, job: String) -> float:
	return (1.0 if job=="肉盾" else 3.0) if ground(id) else 6.0
