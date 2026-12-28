#include "include/fiskindal_tts/flutter_tts_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstring>
#include <mutex>
#include <set>
#include <string>

#if FISKINDAL_HAS_SPEECHD
#include <libspeechd.h>
#endif

#define FLUTTER_TTS_PLUGIN(obj)                                     \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), flutter_tts_plugin_get_type(), \
                              FlutterTtsPlugin))

struct _FlutterTtsPlugin {
  GObject parent_instance;
  FlMethodChannel* channel;
#if FISKINDAL_HAS_SPEECHD
  SPDConnection* spd;
#endif
  bool await_speak_completion;
  bool is_speaking;
  bool is_paused;
  FlMethodCall* pending_speak_call;
  std::mutex* state_mutex;
  std::atomic<bool>* alive;
};

G_DEFINE_TYPE(FlutterTtsPlugin, flutter_tts_plugin, g_object_get_type())

#if FISKINDAL_HAS_SPEECHD
namespace {
FlutterTtsPlugin* g_active_plugin = nullptr;
std::mutex g_active_plugin_mutex;

struct IdleEventData {
  FlutterTtsPlugin* plugin;
  std::string method;
  bool complete_speak_call;
  int speak_result;
};

gboolean dispatch_idle_event(gpointer user_data) {
  auto* data = static_cast<IdleEventData*>(user_data);
  if (data->plugin != nullptr && data->plugin->alive != nullptr &&
      data->plugin->alive->load()) {
    if (data->plugin->channel != nullptr && !data->method.empty()) {
      fl_method_channel_invoke_method(data->plugin->channel,
                                      data->method.c_str(), nullptr, nullptr,
                                      nullptr, nullptr);
    }
    if (data->complete_speak_call) {
      FlMethodCall* pending = nullptr;
      {
        std::lock_guard<std::mutex> lock(*data->plugin->state_mutex);
        data->plugin->is_speaking = false;
        data->plugin->is_paused = false;
        pending = data->plugin->pending_speak_call;
        data->plugin->pending_speak_call = nullptr;
      }
      if (pending != nullptr) {
        g_autoptr(FlValue) res = fl_value_new_int(data->speak_result);
        fl_method_call_respond_success(pending, res, nullptr);
        g_object_unref(pending);
      }
    }
  }
  delete data;
  return G_SOURCE_REMOVE;
}

void post_spd_event(const char* method, bool complete_call, int speak_result) {
  std::lock_guard<std::mutex> lock(g_active_plugin_mutex);
  if (g_active_plugin == nullptr || g_active_plugin->alive == nullptr ||
      !g_active_plugin->alive->load()) {
    return;
  }
  auto* data = new IdleEventData{
      g_active_plugin,
      method != nullptr ? std::string(method) : std::string(),
      complete_call,
      speak_result,
  };
  g_idle_add(dispatch_idle_event, data);
}

void on_spd_begin(size_t /*msg_id*/, size_t /*client_id*/,
                  SPDNotificationType /*type*/) {
  post_spd_event("speak.onStart", false, 1);
}

void on_spd_end(size_t /*msg_id*/, size_t /*client_id*/,
                SPDNotificationType /*type*/) {
  post_spd_event("speak.onComplete", true, 1);
}

void on_spd_cancel(size_t /*msg_id*/, size_t /*client_id*/,
                   SPDNotificationType /*type*/) {
  post_spd_event("speak.onCancel", true, 0);
}

void on_spd_pause(size_t /*msg_id*/, size_t /*client_id*/,
                  SPDNotificationType /*type*/) {
  post_spd_event("speak.onPause", false, 1);
}

void on_spd_resume(size_t /*msg_id*/, size_t /*client_id*/,
                   SPDNotificationType /*type*/) {
  post_spd_event("speak.onContinue", false, 1);
}

void ensure_spd_connection(FlutterTtsPlugin* self) {
  if (self->spd != nullptr) return;
  self->spd = spd_open("fiskindal_tts", "main", nullptr, SPD_MODE_THREADED);
  if (self->spd != nullptr) {
    self->spd->callback_begin = on_spd_begin;
    self->spd->callback_end = on_spd_end;
    self->spd->callback_cancel = on_spd_cancel;
    self->spd->callback_pause = on_spd_pause;
    self->spd->callback_resume = on_spd_resume;
    spd_set_notification_on(self->spd, SPD_BEGIN);
    spd_set_notification_on(self->spd, SPD_END);
    spd_set_notification_on(self->spd, SPD_CANCEL);
    spd_set_notification_on(self->spd, SPD_PAUSE);
    spd_set_notification_on(self->spd, SPD_RESUME);
  }
}

int map_unit_to_spd(double value, double min_val, double max_val) {
  double clamped = std::max(min_val, std::min(max_val, value));
  double normalized = (clamped - min_val) / (max_val - min_val);
  return static_cast<int>(std::round(normalized * 200.0 - 100.0));
}
}  // namespace
#endif

static void respond_int(FlMethodCall* method_call, int value) {
  g_autoptr(FlValue) result = fl_value_new_int(value);
  fl_method_call_respond_success(method_call, result, nullptr);
}

static void respond_bool(FlMethodCall* method_call, bool value) {
  g_autoptr(FlValue) result = fl_value_new_bool(value);
  fl_method_call_respond_success(method_call, result, nullptr);
}

static void flutter_tts_plugin_handle_method_call(FlutterTtsPlugin* self,
                                                  FlMethodCall* method_call) {
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);

  if (strcmp(method, "getSpeechRateValidRange") == 0) {
    g_autoptr(FlValue) range = fl_value_new_map();
    fl_value_set_string_take(range, "min", fl_value_new_string("0.0"));
    fl_value_set_string_take(range, "normal", fl_value_new_string("0.5"));
    fl_value_set_string_take(range, "max", fl_value_new_string("1.0"));
    fl_value_set_string_take(range, "platform", fl_value_new_string("linux"));
    fl_method_call_respond_success(method_call, range, nullptr);
    return;
  }

  if (strcmp(method, "awaitSpeakCompletion") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL) {
      std::lock_guard<std::mutex> lock(*self->state_mutex);
      self->await_speak_completion = fl_value_get_bool(args);
      respond_int(method_call, 1);
    } else {
      respond_int(method_call, 0);
    }
    return;
  }

#if !FISKINDAL_HAS_SPEECHD
  fl_method_call_respond_error(
      method_call, "SPEECHD_UNAVAILABLE",
      "speech-dispatcher (libspeechd-dev) was not available at build time.",
      nullptr, nullptr);
  return;
#else
  ensure_spd_connection(self);
  if (self->spd == nullptr) {
    fl_method_call_respond_error(
        method_call, "SPEECHD_CONNECTION_FAILED",
        "Failed to connect to speech-dispatcher daemon.", nullptr, nullptr);
    return;
  }

  if (strcmp(method, "speak") == 0 || strcmp(method, "speakSsml") == 0) {
    if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_STRING) {
      respond_int(method_call, 0);
      return;
    }
    const bool is_ssml = (strcmp(method, "speakSsml") == 0);
    const gchar* text = fl_value_get_string(args);
    if (text == nullptr || text[0] == '\0') {
      respond_int(method_call, 0);
      return;
    }

    bool should_await = false;
    FlMethodCall* prior_call = nullptr;
    {
      std::lock_guard<std::mutex> lock(*self->state_mutex);
      if (self->is_paused) {
        self->is_paused = false;
        spd_resume(self->spd);
        respond_int(method_call, 1);
        return;
      }
      if (self->is_speaking) {
        respond_int(method_call, 0);
        return;
      }
      self->is_speaking = true;
      should_await = self->await_speak_completion;
      if (should_await) {
        prior_call = self->pending_speak_call;
        self->pending_speak_call = FL_METHOD_CALL(g_object_ref(method_call));
      }
    }
    if (prior_call != nullptr) {
      respond_int(prior_call, 0);
      g_object_unref(prior_call);
    }

    spd_set_data_mode(self->spd, is_ssml ? SPD_DATA_SSML : SPD_DATA_TEXT);
    int msg_id = spd_say(self->spd, SPD_TEXT, text);
    if (msg_id < 0) {
      FlMethodCall* failed_call = nullptr;
      {
        std::lock_guard<std::mutex> lock(*self->state_mutex);
        self->is_speaking = false;
        if (should_await) {
          failed_call = self->pending_speak_call;
          self->pending_speak_call = nullptr;
        }
      }
      if (failed_call != nullptr) {
        respond_int(failed_call, 0);
        g_object_unref(failed_call);
      } else {
        respond_int(method_call, 0);
      }
      return;
    }

    if (!should_await) {
      respond_int(method_call, 1);
    }
    return;
  }

  if (strcmp(method, "stop") == 0) {
    spd_cancel(self->spd);
    FlMethodCall* pending = nullptr;
    {
      std::lock_guard<std::mutex> lock(*self->state_mutex);
      self->is_speaking = false;
      self->is_paused = false;
      pending = self->pending_speak_call;
      self->pending_speak_call = nullptr;
    }
    if (pending != nullptr) {
      respond_int(pending, 0);
      g_object_unref(pending);
    }
    respond_int(method_call, 1);
    return;
  }

  if (strcmp(method, "pause") == 0) {
    spd_pause(self->spd);
    {
      std::lock_guard<std::mutex> lock(*self->state_mutex);
      self->is_paused = true;
    }
    respond_int(method_call, 1);
    return;
  }

  if (strcmp(method, "setLanguage") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_STRING) {
      int rc = spd_set_language(self->spd, fl_value_get_string(args));
      respond_int(method_call, rc == 0 ? 1 : 0);
    } else {
      respond_int(method_call, 0);
    }
    return;
  }

  if (strcmp(method, "setSpeechRate") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_FLOAT) {
      int spd_rate = map_unit_to_spd(fl_value_get_float(args), 0.0, 1.0);
      int rc = spd_set_voice_rate(self->spd, spd_rate);
      respond_int(method_call, rc == 0 ? 1 : 0);
    } else {
      respond_int(method_call, 0);
    }
    return;
  }

  if (strcmp(method, "setPitch") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_FLOAT) {
      int spd_pitch = map_unit_to_spd(fl_value_get_float(args), 0.5, 2.0);
      int rc = spd_set_voice_pitch(self->spd, spd_pitch);
      respond_int(method_call, rc == 0 ? 1 : 0);
    } else {
      respond_int(method_call, 0);
    }
    return;
  }

  if (strcmp(method, "setVolume") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_FLOAT) {
      int spd_vol = map_unit_to_spd(fl_value_get_float(args), 0.0, 1.0);
      int rc = spd_set_volume(self->spd, spd_vol);
      respond_int(method_call, rc == 0 ? 1 : 0);
    } else {
      respond_int(method_call, 0);
    }
    return;
  }

  if (strcmp(method, "getVoices") == 0) {
    g_autoptr(FlValue) list = fl_value_new_list();
    SPDVoice** voices = spd_list_synthesis_voices(self->spd);
    if (voices != nullptr) {
      for (int i = 0; voices[i] != nullptr; ++i) {
        FlValue* map = fl_value_new_map();
        fl_value_set_string_take(
            map, "name",
            fl_value_new_string(voices[i]->name ? voices[i]->name : ""));
        fl_value_set_string_take(
            map, "locale",
            fl_value_new_string(voices[i]->language ? voices[i]->language : ""));
        if (voices[i]->variant != nullptr) {
          fl_value_set_string_take(map, "identifier",
                                   fl_value_new_string(voices[i]->variant));
        }
        fl_value_append_take(list, map);
      }
      free_spd_voices(voices);
    }
    fl_method_call_respond_success(method_call, list, nullptr);
    return;
  }

  if (strcmp(method, "getLanguages") == 0) {
    g_autoptr(FlValue) list = fl_value_new_list();
    std::set<std::string> seen;
    SPDVoice** voices = spd_list_synthesis_voices(self->spd);
    if (voices != nullptr) {
      for (int i = 0; voices[i] != nullptr; ++i) {
        if (voices[i]->language != nullptr && voices[i]->language[0] != '\0') {
          seen.insert(voices[i]->language);
        }
      }
      free_spd_voices(voices);
    }
    for (const std::string& lang : seen) {
      fl_value_append_take(list, fl_value_new_string(lang.c_str()));
    }
    fl_method_call_respond_success(method_call, list, nullptr);
    return;
  }

  if (strcmp(method, "isLanguageAvailable") == 0) {
    if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_STRING) {
      respond_bool(method_call, false);
      return;
    }
    std::string target = fl_value_get_string(args);
    bool found = false;
    SPDVoice** voices = spd_list_synthesis_voices(self->spd);
    if (voices != nullptr) {
      for (int i = 0; voices[i] != nullptr; ++i) {
        if (voices[i]->language != nullptr &&
            target.rfind(voices[i]->language, 0) == 0) {
          found = true;
          break;
        }
      }
      free_spd_voices(voices);
    }
    respond_bool(method_call, found);
    return;
  }

  if (strcmp(method, "setVoice") == 0) {
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* name_val = fl_value_lookup_string(args, "name");
      if (name_val != nullptr &&
          fl_value_get_type(name_val) == FL_VALUE_TYPE_STRING) {
        int rc =
            spd_set_synthesis_voice(self->spd, fl_value_get_string(name_val));
        respond_int(method_call, rc == 0 ? 1 : 0);
        return;
      }
    }
    respond_int(method_call, 0);
    return;
  }

  if (strcmp(method, "clearVoice") == 0) {
    spd_set_voice_type(self->spd, SPD_MALE1);
    respond_int(method_call, 1);
    return;
  }

  fl_method_call_respond_not_implemented(method_call, nullptr);
#endif
}

static void flutter_tts_plugin_dispose(GObject* object) {
  FlutterTtsPlugin* self = FLUTTER_TTS_PLUGIN(object);
  if (self->alive != nullptr) {
    self->alive->store(false);
  }
#if FISKINDAL_HAS_SPEECHD
  {
    std::lock_guard<std::mutex> lock(g_active_plugin_mutex);
    if (g_active_plugin == self) {
      g_active_plugin = nullptr;
    }
  }
  if (self->spd != nullptr) {
    spd_close(self->spd);
    self->spd = nullptr;
  }
#endif
  if (self->pending_speak_call != nullptr) {
    respond_int(self->pending_speak_call, 0);
    g_object_unref(self->pending_speak_call);
    self->pending_speak_call = nullptr;
  }
  delete self->state_mutex;
  self->state_mutex = nullptr;
  delete self->alive;
  self->alive = nullptr;
  g_clear_object(&self->channel);

  G_OBJECT_CLASS(flutter_tts_plugin_parent_class)->dispose(object);
}

static void flutter_tts_plugin_class_init(FlutterTtsPluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = flutter_tts_plugin_dispose;
}

static void flutter_tts_plugin_init(FlutterTtsPlugin* self) {
  self->channel = nullptr;
#if FISKINDAL_HAS_SPEECHD
  self->spd = nullptr;
#endif
  self->await_speak_completion = false;
  self->is_speaking = false;
  self->is_paused = false;
  self->pending_speak_call = nullptr;
  self->state_mutex = new std::mutex();
  self->alive = new std::atomic<bool>(true);
}

static void method_call_cb(FlMethodChannel* /*channel*/,
                           FlMethodCall* method_call, gpointer user_data) {
  FlutterTtsPlugin* plugin = FLUTTER_TTS_PLUGIN(user_data);
  flutter_tts_plugin_handle_method_call(plugin, method_call);
}

void flutter_tts_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  FlutterTtsPlugin* plugin = FLUTTER_TTS_PLUGIN(
      g_object_new(flutter_tts_plugin_get_type(), nullptr));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar),
      "com.fiskindal.fiskindal_tts", FL_METHOD_CODEC(codec));
  plugin->channel = FL_METHOD_CHANNEL(g_object_ref(channel));
#if FISKINDAL_HAS_SPEECHD
  {
    std::lock_guard<std::mutex> lock(g_active_plugin_mutex);
    g_active_plugin = plugin;
  }
#endif
  fl_method_channel_set_method_call_handler(
      channel, method_call_cb, g_object_ref(plugin), g_object_unref);

  g_object_unref(plugin);
}
