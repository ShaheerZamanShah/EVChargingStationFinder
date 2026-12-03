# Volt's own Overpass server: OpenStreetMap data for Pakistan, so the app's
# charger search doesn't depend on the busy public Overpass servers.
#
# Hosted on Railway (see README → "Own charger server on Railway"). Needs a
# volume mounted at /db. First start downloads Geofabrik's Pakistan extract
# and builds the database (takes a while); later starts reuse the volume and
# just apply Geofabrik's daily updates.
#
# Endpoint for the app: https://<your-domain>/api/interpreter
FROM wiktorn/overpass-api:v0.7.62.11

# OVERPASS_USE_AREAS=false: the app only asks for chargers in a box or radius,
#   never by area name, so skip area generation (saves disk, memory and CPU).
# OVERPASS_FASTCGI_PROCESSES=2: plenty for early traffic, and lighter on memory.
ENV OVERPASS_MODE=init \
    OVERPASS_META=no \
    OVERPASS_COMPRESSION=gz \
    OVERPASS_USE_AREAS=false \
    OVERPASS_PLANET_URL=https://download.geofabrik.de/asia/pakistan/pakistan-latest.osm.pbf \
    OVERPASS_DIFF_URL=https://download.geofabrik.de/asia/pakistan/updates/ \
    OVERPASS_UPDATE_SLEEP=3600 \
    OVERPASS_MAX_TIMEOUT=60s \
    OVERPASS_FASTCGI_PROCESSES=2 \
    OVERPASS_PLANET_PREPROCESS='mv /db/planet.osm.bz2 /db/planet.osm.pbf && osmium cat -o /db/planet.osm.bz2 /db/planet.osm.pbf && rm /db/planet.osm.pbf'

# The image serves the API on port 80: point the Railway domain at port 80.
ENV PORT=80
EXPOSE 80
