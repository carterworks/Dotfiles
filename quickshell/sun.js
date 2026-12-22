.pragma library

// The standard sunrise equation: https://en.wikipedia.org/wiki/Sunrise_equation
const DAY = 86400000;
const NOON_2000 = Date.UTC(2000, 0, 1, 12);
const sin = degrees => Math.sin(degrees * Math.PI / 180);
const cos = degrees => Math.cos(degrees * Math.PI / 180);

// Sunrise and sunset, in epoch milliseconds, of the local calendar day `offset` days from `date`.
function day(date, offset, latitude, longitude) {
    const days = Date.UTC(date.getFullYear(), date.getMonth(), date.getDate() + offset, 12) - NOON_2000;
    const noon = days / DAY - longitude / 360;
    const anomaly = 357.5291 + 0.98560028 * noon;
    const ecliptic = anomaly + 1.9148 * sin(anomaly) + 0.02 * sin(2 * anomaly) + 0.0003 * sin(3 * anomaly) + 282.9372;
    const transit = noon + 0.0053 * sin(anomaly) - 0.0069 * sin(2 * ecliptic);
    const sinTilt = sin(ecliptic) * sin(23.4397);
    const cosHalf = (sin(-0.833) - sin(latitude) * sinTilt) / (cos(latitude) * Math.sqrt(1 - sinTilt * sinTilt));
    // Clamped for polar day and night, when the sun never crosses the horizon.
    const half = Math.acos(Math.max(-1, Math.min(1, cosHalf))) / (2 * Math.PI);
    return { sunrise: NOON_2000 + (transit - half) * DAY, sunset: NOON_2000 + (transit + half) * DAY };
}

// Whether the sun is down at `date`, and when that next changes.
function schedule(date, latitude, longitude) {
    const now = date.getTime();
    const today = day(date, 0, latitude, longitude);
    if (now < today.sunrise) return { dark: true, next: today.sunrise };
    if (now < today.sunset) return { dark: false, next: today.sunset };
    return { dark: true, next: day(date, 1, latitude, longitude).sunrise };
}
