#include <dlfcn.h>
#include <libgen.h>
#include <limits.h>
#include <string>
#include <unistd.h>

#include "my_application.h"

namespace {

// Pre-load QuickJS with RTLD_DEEPBIND before libmpv/libmujs enters the global
// symbol scope, preventing `js_malloc` symbol collision between QuickJS and MuJS.
void PreloadQuickJsWithDeepbind() {
  char exe_path[PATH_MAX];
  ssize_t len = readlink("/proc/self/exe", exe_path, sizeof(exe_path) - 1);
  if (len <= 0) return;
  exe_path[len] = '\0';
  std::string dir = dirname(exe_path);
  std::string qjs_path = dir + "/lib/libquickjs_c_bridge_plugin.so";
  dlopen(qjs_path.c_str(), RTLD_LAZY | RTLD_LOCAL | RTLD_DEEPBIND);
}

}  // namespace

int main(int argc, char** argv) {
  PreloadQuickJsWithDeepbind();
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
