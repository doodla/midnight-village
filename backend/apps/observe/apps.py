from django.apps import AppConfig


class ObserveConfig(AppConfig):
    default_auto_field = "django.db.models.BigAutoField"
    name = "apps.observe"
    label = "observe"

    def ready(self) -> None:
        from django.core.signals import got_request_exception

        from apps.core.channel_layer import BatchingRedisChannelLayer
        from apps.core.failures import failed
        from apps.core.timers import register_job_module

        from . import counts, diary

        register_job_module("apps.observe.storage")
        failed.connect(counts.on_failure, dispatch_uid="observe.failed")
        got_request_exception.connect(
            counts.on_request_exception, dispatch_uid="observe.request"
        )

        if diary.ON:
            BatchingRedisChannelLayer.rider = staticmethod(diary.ride)
