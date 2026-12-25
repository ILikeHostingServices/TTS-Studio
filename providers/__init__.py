# providers/__init__.py
# 2026-12-25
# Version: v1.0.0
#
# PURPOSE:
# The list of text-to-speech providers, in the order the window shows them.
# To add one: write a module with NAME, KEY_SERVICE, ENGINES, USES_REGION,
# DEFAULT_VOICE, synthesize(request, work_dir), and voices(engine, region),
# then add it to the list below. A new API key also goes in keystore.SERVICES.

from providers import elevenlabs, polly, telnyx

ALL = {module.NAME: module for module in (telnyx, polly, elevenlabs)}
