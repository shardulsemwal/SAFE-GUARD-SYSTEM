#!/bin/sh
# The geolocator Swift Package reads this at package-resolution time.
export BYPASS_PERMISSION_LOCATION_ALWAYS=1
exec flutter "$@"
