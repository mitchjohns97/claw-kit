# Voice — Text-to-Speech

Send audio messages to ${OWNER_NAME} via iMessage and support voice-based
conversation modes. Uses OpenClaw's native TTS system.

## When to use
- When ${OWNER_NAME} asks to "hear" something or requests audio
- When ${OWNER_NAME} says "read this to me" or "say this out loud"
- During Salon conversations when voice mode is preferred
- When sending long-form content that's better consumed as audio
- NOT for every message — only when audio adds value or is requested

## Providers (in priority order)

### ElevenLabs (recommended)
- Most natural and expressive voices
- Model `eleven_v3` for expressiveness, `eleven_flash_v2_5` for speed
- Supports audio tags: `[whispers]`, `[laughs]`, `[sighs]`, `[excited]`
- Requires API key from https://elevenlabs.io/app/settings/api-keys
- Cost: ~$0.30 per 1,000 characters (Starter plan has 30k chars/month)

### OpenAI TTS
- Good quality, simpler setup (uses existing OpenAI key)
- Voices: alloy, echo, fable, onyx, nova, shimmer
- Model `gpt-4o-mini-tts` for cost efficiency, `tts-1-hd` for quality
- Cost: $0.015 per 1,000 characters

### Edge TTS (free fallback)
- Microsoft neural voices, no API key needed
- Good enough for basic narration, less expressive
- Voice: `en-US-MichelleNeural` (default) or `en-US-GuyNeural`

## iMessage delivery
iMessage receives TTS audio as file attachments (not native voice notes).
BlueBubbles handles the attachment delivery. The audio arrives as a playable
audio file in the conversation.

For the best experience:
- Keep audio under 2 minutes (under ~3,000 characters of source text)
- For longer content, break into multiple audio messages
- Always include a brief text summary alongside audio so ${OWNER_NAME} can
  skim before deciding to listen

## Configuration

TTS is configured in openclaw.json under `messages.tts`:

```json
{
  "messages": {
    "tts": {
      "auto": "inbound",
      "provider": "elevenlabs",
      "maxTextLength": 4000,
      "timeoutMs": 30000,
      "elevenlabs": {
        "apiKey": "your_key",
        "voiceId": "selected_voice_id",
        "modelId": "eleven_v3",
        "voiceSettings": {
          "stability": 0.5,
          "similarityBoost": 0.75,
          "speed": 1.0
        }
      }
    }
  }
}
```

### Auto modes
- `"off"` — TTS only when explicitly requested via /tts command
- `"inbound"` — respond with audio when ${OWNER_NAME} sends audio first
- `"always"` — all replies include audio (not recommended for iMessage)

### Recommended iMessage setup
Use `"auto": "inbound"` as default. This means the agent responds normally
with text, but if ${OWNER_NAME} sends a voice note (or asks for audio),
the agent responds in kind. The agent can also proactively send audio
when the content suits it (Salon conversations, narrated summaries).

## Slash commands
- `/tts on` — enable TTS for this session
- `/tts off` — disable TTS
- `/tts always` — all replies as audio
- `/tts voice [name]` — switch voice
- `/tts status` — show current config

## sag CLI (local playback)
The `sag` CLI tool provides local TTS playback on the Mac:
- `sag "Hello there"` — speak text locally
- `sag speak -v "Roger" "Hello"` — specify voice
- `sag voices` — list available voices
Install: `brew install steipete/tap/sag`

This is useful for the agent to play audio locally (e.g., alerts when
${OWNER_NAME} is at the machine) but not for sending audio via iMessage.

## Talk Mode (stretch goal)
OpenClaw supports always-on voice via the macOS companion app or an iOS node:
- Wake word detection → listen → transcribe → respond → speak
- Config: `talk.apiKey`, `talk.voiceId`, `talk.interruptOnSpeech`
- Docs: https://docs.openclaw.ai/nodes/talk
- This enables something close to a FaceTime-like experience but through
  the OpenClaw node rather than actual FaceTime

### FaceTime audio (not currently supported)
There is no reliable way to programmatically place or receive FaceTime calls.
Apple doesn't expose FaceTime APIs. The closest alternatives are:
- Talk Mode via macOS/iOS node (real-time voice, similar experience)
- Sending audio messages via iMessage (asynchronous voice)
- WebChat with voice enabled (browser-based, real-time)

## Voice for Salon conversations
When in a Salon conversation with TTS enabled, adapt output for listening:
- Shorter paragraphs, natural sentence rhythm
- Use the `[[tts:text]]` directive for expressive tags when appropriate:
  `[[tts:text]]So here's the thing about Napoleon's strategy...[short pause]
  it wasn't just about military genius.[[/tts:text]]`
- Keep individual audio clips under 90 seconds
- Between major topic shifts, send text then audio separately

## Rules
- Don't send audio for simple factual answers — text is faster
- Always include a text fallback (the text message the audio was generated from)
- Don't use TTS for code, URLs, file paths, or technical output
- If TTS fails, send the text response normally — never fail silently
- Log TTS usage in activity.log (it costs money)
- Respect audio hours — don't send audio messages late at night
