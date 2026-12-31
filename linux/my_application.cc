#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

namespace {
constexpr char kAppearanceChannel[] = "cash_lens/window_appearance";
constexpr char kDarkClass[] = "cash-lens-dark-titlebar";
constexpr char kCssProviderKey[] = "cash-lens-titlebar-css";

// Scoped GTK 3 client-side decorations. This provider only affects the named
// class on the requested window/header bar, never GtkSettings or OS themes.
constexpr char kDarkTitlebarCss[] = R"CSS(
headerbar.cash-lens-dark-titlebar,
headerbar.cash-lens-dark-titlebar:backdrop {
  background-color: #181b21;
  background-image: none;
  color: #e9edf4;
  border-color: #383e49;
  box-shadow: none;
  text-shadow: none;
}
headerbar.cash-lens-dark-titlebar label,
headerbar.cash-lens-dark-titlebar image {
  color: #e9edf4;
  text-shadow: none;
}
headerbar.cash-lens-dark-titlebar button.titlebutton,
headerbar.cash-lens-dark-titlebar button.titlebutton:backdrop {
  background-color: transparent;
  background-image: none;
  color: #e9edf4;
  border-color: transparent;
  box-shadow: none;
  text-shadow: none;
}
headerbar.cash-lens-dark-titlebar button.titlebutton:hover,
headerbar.cash-lens-dark-titlebar button.titlebutton:active {
  background-color: #34415e;
  border-color: #383e49;
}
headerbar.cash-lens-dark-titlebar button.titlebutton.close:hover,
headerbar.cash-lens-dark-titlebar button.titlebutton.close:active {
  background-color: #90424b;
}
window.cash-lens-dark-titlebar decoration {
  border-color: #383e49;
}
)CSS";

struct ScopedCssProvider {
  GdkScreen* screen;
  GtkCssProvider* provider;
};

void free_css_provider(gpointer data) {
  auto* scoped = static_cast<ScopedCssProvider*>(data);
  gtk_style_context_remove_provider_for_screen(
      scoped->screen, GTK_STYLE_PROVIDER(scoped->provider));
  g_object_unref(scoped->provider);
  g_object_unref(scoped->screen);
  delete scoped;
}

bool set_dark_titlebar(GtkWindow* window, bool enabled, GError** error) {
  GtkWidget* widget = GTK_WIDGET(window);
  GtkWidget* titlebar = gtk_window_get_titlebar(window);

  if (enabled && titlebar != nullptr &&
      g_object_get_data(G_OBJECT(window), kCssProviderKey) == nullptr) {
    g_autoptr(GtkCssProvider) provider = gtk_css_provider_new();
    if (!gtk_css_provider_load_from_data(provider, kDarkTitlebarCss, -1, error)) {
      return false;
    }
    GdkScreen* screen = gtk_window_get_screen(window);
    auto* scoped = new ScopedCssProvider{
        GDK_SCREEN(g_object_ref(screen)),
        GTK_CSS_PROVIDER(g_object_ref(provider))};
    gtk_style_context_add_provider_for_screen(
        screen, GTK_STYLE_PROVIDER(provider), GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    g_object_set_data_full(G_OBJECT(window), kCssProviderKey, scoped,
                           free_css_provider);
  }

  auto update_class = [enabled](GtkWidget* target) {
    GtkStyleContext* style = gtk_widget_get_style_context(target);
    if (enabled) {
      gtk_style_context_add_class(style, kDarkClass);
    } else {
      gtk_style_context_remove_class(style, kDarkClass);
    }
    gtk_widget_queue_draw(target);
  };
  update_class(widget);
  if (titlebar != nullptr) {
    update_class(titlebar);
  }

#ifdef GDK_WINDOWING_X11
  // Traditional server-side decorations are owned by the X11 window manager.
  // Publish the standard GTK per-window hint; WMs that do not honor it retain
  // their own decoration style. Never change the screen's application theme.
  GdkWindow* native = gtk_widget_get_window(widget);
  if (native != nullptr && GDK_IS_X11_WINDOW(native)) {
    gdk_x11_window_set_utf8_property(native, "_GTK_THEME_VARIANT",
                                     enabled ? "dark" : nullptr);
  }
#endif
  return true;
}

void free_window_ref(gpointer data) {
  auto* weak = static_cast<GWeakRef*>(data);
  g_weak_ref_clear(weak);
  delete weak;
}

void appearance_method_call(FlMethodChannel* channel,
                            FlMethodCall* method_call,
                            gpointer user_data) {
  if (g_strcmp0(fl_method_call_get_name(method_call), "setDarkMode") != 0) {
    fl_method_call_respond_not_implemented(method_call, nullptr);
    return;
  }
  FlValue* args = fl_method_call_get_args(method_call);
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_BOOL) {
    fl_method_call_respond_error(method_call, "invalid-argument",
                                 "setDarkMode expects a boolean.", nullptr,
                                 nullptr);
    return;
  }

  auto* weak = static_cast<GWeakRef*>(user_data);
  g_autoptr(GObject) window = G_OBJECT(g_weak_ref_get(weak));
  if (window == nullptr) {
    fl_method_call_respond_error(method_call, "window-unavailable",
                                 "Window is no longer available.", nullptr,
                                 nullptr);
    return;
  }
  g_autoptr(GError) error = nullptr;
  if (!set_dark_titlebar(GTK_WINDOW(window), fl_value_get_bool(args), &error)) {
    fl_method_call_respond_error(method_call, "appearance-error",
                                 error != nullptr ? error->message : nullptr,
                                 nullptr, nullptr);
    return;
  }
  fl_method_call_respond_success(method_call, nullptr, nullptr);
}

void register_window_appearance(FlView* view, GtkWindow* window) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlBinaryMessenger* messenger =
      fl_engine_get_binary_messenger(fl_view_get_engine(view));
  FlMethodChannel* channel = fl_method_channel_new(
      messenger, kAppearanceChannel, FL_METHOD_CODEC(codec));
  auto* weak = new GWeakRef;
  g_weak_ref_init(weak, G_OBJECT(window));
  fl_method_channel_set_method_call_handler(
      channel, appearance_method_call, weak, free_window_ref);
  // Own the handler for exactly the native window's lifetime.
  g_object_set_data_full(G_OBJECT(window), "cash-lens-window-appearance",
                         channel, g_object_unref);
}
}  // namespace

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "cash_lens");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "cash_lens");
  }

  gtk_window_set_default_size(window, 1280, 720);
  gtk_widget_show(GTK_WIDGET(window));

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  register_window_appearance(view, window);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application, gchar*** arguments, int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
     g_warning("Failed to register: %s", error->message);
     *exit_status = 1;
     return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line = my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID,
                                     "flags", G_APPLICATION_NON_UNIQUE,
                                     nullptr));
}
