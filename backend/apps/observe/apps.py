from django.apps import AppConfig


class ObserveConfig(AppConfig):
    default_auto_field = "django.db.models.BigAutoField"
    name = "apps.observe"
    label = "observe"

    def ready(self) -> None:
        from apps.core.channel_layer import BatchingRedisChannelLayer

        from . import diary

        BatchingRedisChannelLayer.rider = staticmethod(diary.ride)
