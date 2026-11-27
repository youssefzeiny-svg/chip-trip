extends RefCounted
## Level / XP / daily-reward numbers. Pure maths, used by the server to decide
## and by the client only to draw bars. Change the numbers here, nowhere else.

const XP_PER_HAND := 10        # for every hand you are dealt into
const XP_PER_WIN := 25         # extra, for winning any pot
const XP_STEP := 100           # going from level L to L+1 costs L * XP_STEP

const START_CHIPS := 10000     # play money a brand new account starts with
const DAILY_BASE := 1000       # daily sign-in reward on day 1 of a streak
const DAILY_STREAK_BONUS := 250   # added per consecutive day ...
const DAILY_STREAK_CAP := 7       # ... up to this many days in a row
const SECONDS_PER_DAY := 86400


## Total XP needed to BE at `level` (level 1 = 0 XP).
static func xp_for_level(level: int) -> int:
	var l: int = maxi(1, level)
	return XP_STEP * l * (l - 1) / 2


static func level_for_xp(xp: int) -> int:
	var level := 1
	while xp >= xp_for_level(level + 1):
		level += 1
	return level


## {"level": int, "into": xp earned inside this level, "needed": xp this level costs}
static func progress(xp: int) -> Dictionary:
	var level: int = level_for_xp(xp)
	var base: int = xp_for_level(level)
	return {
		"level": level,
		"into": xp - base,
		"needed": xp_for_level(level + 1) - base,
	}


## Days since 1970 (UTC). Two logins on the same number are "the same day".
static func day_number(unix_seconds: int) -> int:
	return floori(unix_seconds / float(SECONDS_PER_DAY))


## Chips granted for the `streak`-th consecutive daily claim (streak starts at 1).
static func daily_reward(streak: int) -> int:
	var s: int = clampi(streak, 1, DAILY_STREAK_CAP)
	return DAILY_BASE + DAILY_STREAK_BONUS * (s - 1)
