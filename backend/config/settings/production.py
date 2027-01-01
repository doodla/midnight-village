"""
Production settings for Midnight Village.

These settings are for the production environment.
"""

import os

from dotenv import load_dotenv

from .base import *

load_dotenv()

SECRET_KEY = os.environ["SECRET_KEY"]

DEBUG = False

ALLOWED_HOSTS = os.environ.get("ALLOWED_HOSTS", "").split(",")

# Database
DATABASES = {
    "default": {
        "ENGINE": "django.db.backends.postgresql",
        "NAME": os.environ.get("DB_NAME", "midnight_village"),
        "USER": os.environ["DB_USER"],
        "PASSWORD": os.environ["DB_PASSWORD"],
        "HOST": os.environ["DB_HOST"],
        "PORT": os.environ.get("DB_PORT", "5432"),
        # A pooled connection returns to the pool at the end of a request.
        "CONN_MAX_AGE": 0,
        "OPTIONS": {
            "pool": True,
        },
    }
}

# Security settings
SECURE_SSL_REDIRECT = True
SESSION_COOKIE_SECURE = True
CSRF_COOKIE_SECURE = True
SECURE_HSTS_SECONDS = 31536000
SECURE_HSTS_INCLUDE_SUBDOMAINS = True
SECURE_HSTS_PRELOAD = True
SECURE_CONTENT_TYPE_NOSNIFF = True

# CORS
CORS_ALLOWED_ORIGINS = os.environ.get("CORS_ALLOWED_ORIGINS", "").split(",")
CORS_ALLOWED_ORIGINS = [o for o in CORS_ALLOWED_ORIGINS if o]  # Filter empty strings

# Channels - Redis is only the channel layer (it lets several processes share
# socket groups). It does NOT make this settings module multi-process safe: the
# game timers use ONUW_TIMER_BACKEND = "memory" (threading.Timer in this process,
# durable rows in the database; apps/core/timers.py), so run exactly ONE server
# process here. Presence is rows with heartbeats and is never reset at start-up.
# For several instances use config.settings.vercel (queue-fired timers) and read
# docs/dev/deploy-vercel.md.
CHANNEL_LAYERS = {
    "default": {
        "BACKEND": "apps.core.channel_layer.BatchingRedisChannelLayer",
        "CONFIG": {
            # All tables on a worker share one Redis queue. Allow a burst of
            # 10 simultaneous reveals and reconnects with room for presence
            # updates. Each phone's local buffer stays at 100.
            "channel_capacity": {"specific.*!*": 512},
            "hosts": [os.environ.get("REDIS_URL", "redis://localhost:6379/0")],
        },
    },
}
