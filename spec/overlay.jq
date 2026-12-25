# Patches applied by generate.sh to Bazarr's spec. Each section fixes one
# defect of the exported spec; the comment says why, citing the Bazarr source
# that defines the shape.
#
# Input: spec/bazarr-<version>.json (Swagger 2.0, as Bazarr serves it) after
# openapi-generator's own conversion to OpenAPI 3.0. The overlay targets 3.0
# because the converter drops `collectionFormat: multi` on formData arrays,
# and only a 3.0 `encoding` (style form, explode) makes the generated client
# repeat a form key per value.
#
# Usage: jq -f spec/overlay.jq openapi.json

def str: {type: "string"};
def int: {type: "integer"};
def bool: {type: "boolean"};
def strs: {type: "array", items: str};
def nullable: . + {nullable: true};
def ref($name): {"$ref": "#/components/schemas/\($name)"};
def list_of($name): {type: "array", items: ref($name)};
def json($schema): {content: {"application/json": {schema: $schema}}};

def unauthorized: {"401": {description: "Not Authenticated"}};

def expect(condition; $message):
  if condition then . else error("spec/overlay.jq: \($message); review the overlay against this Bazarr version") end;

# Fail instead of silently re-creating or overwriting what a new Bazarr changed.
expect(.paths["/system/languages"].get.responses["200"].content == {}; "GET /system/languages changed")
| expect(.paths["/system/languages/profiles"].get.responses["200"].content == {}; "GET /system/languages/profiles changed")
| expect(.paths["/system/settings"] == null; "/system/settings is no longer hidden")

# flask-restx emits `"host": null` and `"schemes": null` (invalid in Swagger
# 2.0), which converts to the relative server "/api": the client had no usable
# default host. Default to Bazarr's own default address.
| .servers = [{url: "http://localhost:6767/api"}]

# Bazarr declares `default: []` on array query parameters; the 3.0 converter
# writes it as the string "[]", which fails spec validation. Parse it back.
| .paths[][] |= (
    if type == "object" and has("parameters") then
      .parameters |= map(
        if .schema.type == "array" and (.schema.default | type) == "string"
        then .schema.default |= fromjson
        else . end)
    else . end)

# Every response below was declared without a schema, so the generated methods
# returned None. Models follow what Bazarr 1.6.2 returns, not its frontend types
# (see the comments on each field).
| .components.schemas += {
    # bazarr/api/system/languages.py (Languages.get)
    Language: {
      type: "object",
      required: ["name", "code2", "code3", "enabled"],
      properties: {
        name: str,
        code2: (str + {description: "ISO 639-1 code; the value `languages-enabled` takes."}),
        code3: (str + {description: "ISO 639-2/B code."}),
        enabled: bool
      }
    },

    # Bazarr stores these flags as the strings "True"/"False" and compares
    # them as strings (subtitles/indexer/series.py), so a JSON boolean would be
    # stored, returned and silently never match.
    PythonBoolean: {type: "string", enum: ["True", "False"]},

    # constants.py HI_EXCLUDED: "Excluded" drops hearing-impaired subtitles.
    HiPreference: {type: "string", enum: ["True", "False", "Excluded"]},

    # One entry of a profile's `items`, stored as JSON as sent.
    # database.py upgrade_languages_profile_values backfills audio_exclude and
    # audio_only_include at startup, so all fields are always present.
    LanguageProfileItem: {
      type: "object",
      required: ["id", "language", "hi", "forced", "audio_exclude", "audio_only_include"],
      properties: {
        id: (int + {description: "Item id within the profile; `cutoff` refers to it."}),
        language: (str + {description: "Language code2, as in Language.code2."}),
        hi: ref("HiPreference"),
        forced: ref("PythonBoolean"),
        audio_exclude: ref("PythonBoolean"),
        audio_only_include: ref("PythonBoolean")
      }
    },

    # database.py update_profile_id_list (read) and api/system/settings.py
    # SystemSettings.post (write). The write path reads item['cutoff'] and
    # item['originalFormat'] unconditionally, so both are required even when
    # null; `tag` is optional there.
    LanguageProfile: {
      type: "object",
      required: ["profileId", "name", "cutoff", "items", "mustContain", "mustNotContain", "originalFormat"],
      properties: {
        profileId: int,
        name: str,
        cutoff: (int | nullable + {description: "Item id to stop at, 65535 for any item, null for none."}),
        items: list_of("LanguageProfileItem"),
        mustContain: strs,
        mustNotContain: strs,
        # Stored with int(); Bazarr returns 0/1 (or null), never a boolean.
        originalFormat: (int | nullable + {description: "1 to keep the original subtitle format, else 0."}),
        tag: (str | nullable)
      }
    },

    # app/config.py validators for `general.*`. All optional so a key missing
    # from a config does not break reading the rest; keys added by later Bazarr
    # versions land in additional_properties.
    GeneralSettings: {
      type: "object",
      additionalProperties: true,
      properties: {
        adaptive_searching: bool,
        adaptive_searching_delay: str,
        adaptive_searching_delta: str,
        anti_captcha_provider: (str | nullable),
        auto_update: bool,
        base_url: str,
        branch: str,
        chmod: str,
        chmod_enabled: bool,
        concurrent_jobs: int,
        days_to_upgrade_subs: int,
        debug: bool,
        default_und_audio_lang: str,
        default_und_embedded_subtitles_lang: str,
        disable_all_providers_ssl_verify: bool,
        dont_notify_manual_actions: bool,
        embedded_subs_show_desired: bool,
        embedded_subtitles_parser: str,
        enable_strm_support: bool,
        enabled_integrations: strs,
        enabled_providers: strs,
        external_webhook_password: str,
        external_webhook_url: str,
        external_webhook_username: str,
        hi_extension: str,
        hostname: str,
        ignore_ass_subs: bool,
        ignore_pgs_subs: bool,
        ignore_vobsub_subs: bool,
        instance_name: str,
        ip: str,
        language_equals: strs,
        minimum_score: int,
        minimum_score_movie: int,
        movie_default_enabled: bool,
        # Validated as is_type_of=(int, str): a profile id, or "" when unset.
        # Swagger 2.0 has no union type, so it is left untyped.
        movie_default_profile: {description: "Profile id (int), or \"\" when unset."},
        movie_tag_enabled: bool,
        multithreading: bool,
        notify_if_nothing_is_missing_for_signalr_event: bool,
        page_size: int,
        parse_embedded_audio_track: bool,
        path_mappings: {type: "array", items: strs},
        path_mappings_movie: {type: "array", items: strs},
        port: int,
        postprocessing_cmd: str,
        postprocessing_threshold: int,
        postprocessing_threshold_movie: int,
        remove_profile_tags: strs,
        serie_default_enabled: bool,
        serie_default_profile: {description: "Profile id (int), or \"\" when unset."},
        serie_tag_enabled: bool,
        show_live_badge: bool,
        single_language: bool,
        skip_hashing: bool,
        subfolder: str,
        subfolder_custom: str,
        # Stored comma-joined; get_settings returns it as a list.
        subzero_mods: strs,
        theme: str,
        upgrade_frequency: int,
        upgrade_manual: bool,
        upgrade_subs: bool,
        use_embedded_subs: bool,
        use_external_webhook: bool,
        use_jellyfin: bool,
        use_plex: bool,
        use_postprocessing: bool,
        use_postprocessing_threshold: bool,
        use_postprocessing_threshold_movie: bool,
        use_radarr: bool,
        use_scenename: bool,
        use_sonarr: bool,
        use_whisper_fallback: bool,
        use_whisper_fallback_series: bool,
        utf8_encode: bool,
        wanted_search_frequency: int,
        wanted_search_frequency_movie: int
      }
    },

    # app/config.py get_settings: one object per config section, plus
    # `notifications`. Only `general` is typed; every other section is kept
    # as-is in additional_properties. The response includes secrets
    # (auth.apikey, provider passwords).
    Settings: {
      type: "object",
      additionalProperties: true,
      required: ["general"],
      properties: {
        general: ref("GeneralSettings")
      }
    }
  }

| .paths["/system/languages"].get.responses["200"] += json(list_of("Language"))
| .paths["/system/languages/profiles"].get.responses["200"] += json(list_of("LanguageProfile"))

# api/system/settings.py hides SystemSettings from the spec
# (@api_ns_system_settings.hide). Both methods use @authenticate, so the
# global `apikey` security (X-API-KEY header) applies.
| .paths["/system/settings"] = {
    get: {
      operationId: "get_system_settings",
      summary: "Get all settings",
      tags: ["systemSettings"],
      responses: ({"200": ({description: "Success"} + json(ref("Settings")))} + unauthorized)
    },

    # Bazarr reads request.form, so the body is form-encoded. Every field is
    # optional: an absent field leaves that setting unchanged. save_settings
    # accepts any `settings-<section>-<key>` key, but the generator only emits
    # declared properties, so only the keys this client needs are listed.
    post: {
      operationId: "post_system_settings",
      summary: "Save settings, enabled languages and language profiles",
      tags: ["systemSettings"],
      requestBody: {
        content: {
          "application/x-www-form-urlencoded": {
            schema: {
              type: "object",
              properties: {
                "languages-enabled": (strs + {description: "Language code2 values to enable; all others are disabled. An empty list changes nothing."}),
                "languages-profiles": (str + {description: "JSON array of LanguageProfile: the complete list. Profiles matching an existing profileId are updated, new ones are added, and existing profiles left out are deleted."}),
                # Booleans: the client sends "true"/"false", which
                # save_settings converts; "True" fails validation with 406.
                "settings-general-serie_default_enabled": bool,
                "settings-general-serie_default_profile": (int + {description: "Profile id."}),
                "settings-general-movie_default_enabled": bool,
                "settings-general-movie_default_profile": (int + {description: "Profile id."})
              }
            },
            # request.form.getlist: one repeated key per code, never comma-joined.
            encoding: {"languages-enabled": {style: "form", explode: true}}
          }
        }
      },
      responses: ({
        "204": {description: "Saved"},
        # flask-restx serializes the ValidationError message as a JSON string.
        # Languages and profiles are written before settings are validated.
        "406": ({description: "The settings-* fields failed validation and were not saved. languages-enabled and languages-profiles from the same request are already saved."} + json(str))
      } + unauthorized)
    }
  }
