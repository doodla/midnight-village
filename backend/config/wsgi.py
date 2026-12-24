"""
WSGI config for Midnight Village.

It exposes the WSGI callable as a module-level variable named ``application``.
"""

import os

from django.core.wsgi import get_wsgi_application

# The live server names its own settings (config.settings.vercel) in the environment;
# this default is for a local run.
os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.settings.development")

application = get_wsgi_application()
