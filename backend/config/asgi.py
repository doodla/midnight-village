"""
ASGI config for Midnight Village.

Configures both HTTP and WebSocket protocol routing.
"""

import asyncio
import os
import threading

import django
from django.core.handlers.asgi import ASGIHandler

from asgiref.sync import sync_to_async
from channels.routing import ProtocolTypeRouter
from channels.security.websocket import AllowedHostsOriginValidator

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.settings.development")

# Initialize Django ASGI application early to ensure the AppRegistry
# is populated before importing code that may import ORM models.
django.setup(set_prefix=False)

from apps.core.queue_send import keep_from  # noqa: E402
from apps.core.routing import SocketRouter  # noqa: E402
from apps.core.routing import websocket_urlpatterns as core_ws  # noqa: E402

# Rebuild running games' timers (lost with the previous process). Only an ASGI
# server imports this module outside the tests, and the test settings switch
# it off (ONUW_RECOVER_TIMERS_ON_START).
from apps.onuw.recovery import run_startup_recovery  # noqa: E402
from apps.onuw.routing import websocket_urlpatterns as onuw_ws  # noqa: E402

run_startup_recovery()


class HTTPHandler(ASGIHandler):
    """Run our synchronous HTTP stack in one trip to the request thread.

    Django's async chain otherwise bounces from synchronous middleware to
    the socket loop and back for view middleware, the DRF view and rendering.
    During mass reconnects each trip queues behind another wave of sockets.
    Keep Django's ASGI request lifecycle, including disconnect handling and
    thread-sensitive database cleanup.
    """

    def load_middleware(self, is_async=False):
        super().load_middleware()  # Defaults to the synchronous chain.

    _limits = threading.local()

    async def get_response_async(self, request):
        respond = sync_to_async(self.get_response, thread_sensitive=True)
        if request.method != "POST":
            return await respond(request)
        # Leave room for handshakes and socket actions when every phone
        # retries at once. Each ASGI loop owns its own semaphore.
        loop = asyncio.get_running_loop()
        if getattr(self._limits, "loop", None) is not loop:
            self._limits.loop = loop
            self._limits.posts = asyncio.Semaphore(6)
        async with self._limits.posts:
            return await respond(request)


class Router(ProtocolTypeRouter):
    """Each request and handshake brings the newest token a timer is sent with."""

    async def __call__(self, scope, receive, send):
        keep_from(scope.get("headers") or ())
        return await super().__call__(scope, receive, send)


django_asgi_app = HTTPHandler()
application = Router(
    {
        "http": django_asgi_app,
        "websocket": AllowedHostsOriginValidator(SocketRouter([*core_ws, *onuw_ws])),
    }
)
