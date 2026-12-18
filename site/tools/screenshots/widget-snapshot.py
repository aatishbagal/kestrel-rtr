# Prints the widgets' snapshot file for the screenshot simulator: invented demo values only. The parked spot is the
# demo route's start, over open ocean. Dates are seconds since 2001-01-01, as Swift's JSONEncoder writes them.
import datetime
import json

reference = datetime.datetime(2001, 1, 1, tzinfo=datetime.timezone.utc)
now = datetime.datetime.now().astimezone()
monday = (now - datetime.timedelta(days=now.weekday())).replace(hour=0, minute=0, second=0, microsecond=0)
seconds = lambda moment: (moment - reference).total_seconds()

print(json.dumps({
    "version": 2,
    "parked": {"name": "Sample parking", "latitude": -35, "longitude": -125},
    "fuelBars": 6,
    "fuelReadAt": seconds(now),
    "odometerKm": 6240,
    "recording": "idle",
    "week": {"start": seconds(monday), "distance": 48200, "rideCount": 3},
    "pinned": [],
    "theme": "red",
}))
