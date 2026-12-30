#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "rime_api_stdbool.h"
#include "rime_api.h"

static int fail(const char *message) {
  fprintf(stderr, "FAIL: %s\n", message);
  return 1;
}

static int expect_string(const char *actual,
                         const char *expected,
                         const char *label) {
  printf("%s=%s\n", label, actual ? actual : "(null)");
  if (!actual || strcmp(actual, expected) != 0) {
    fprintf(stderr, "FAIL: %s expected %s\n", label, expected);
    return 1;
  }
  return 0;
}

int main(int argc, char **argv) {
  if (argc != 10 && argc != 12) {
    fprintf(stderr,
            "usage: %s <shared> <user> <staging> <light> <dark> <layout> "
            "<page_size> <config_key> <expected_value> [<config_key2> "
            "<expected_value2>]\n",
            argv[0]);
    return 2;
  }

  const char *shared_dir = argv[1];
  const char *user_dir = argv[2];
  const char *staging_dir = argv[3];
  const char *expected_light = argv[4];
  const char *expected_dark = argv[5];
  const char *expected_layout = argv[6];
  const int expected_page_size = atoi(argv[7]);
  const char *config_key = argv[8];
  const char *expected_config_value = argv[9];
  const char *config_key2 = argc == 12 ? argv[10] : NULL;
  const char *expected_config_value2 = argc == 12 ? argv[11] : NULL;

  char log_dir[1024];
  snprintf(log_dir, sizeof(log_dir), "%s/logs", user_dir);

  RimeTraits traits = {0};
  RIME_STRUCT_INIT(RimeTraits, traits);
  traits.shared_data_dir = shared_dir;
  traits.user_data_dir = user_dir;
  traits.staging_dir = staging_dir;
  traits.log_dir = log_dir;
  traits.distribution_code_name = "RimeFlowThemeVerify";
  traits.distribution_name = "RimeFlow Theme Verify";
  traits.app_name = "rime.rimeflow-theme-verify";

  RimeApi_stdbool *api = rime_get_api_stdbool();
  api->setup(&traits);
  api->initialize(NULL);
  if (!api->start_maintenance(false)) {
    api->finalize();
    return fail("start_maintenance");
  }
  api->join_maintenance_thread();
  (void)api->deploy_config_file("squirrel.yaml", "config_version");

  RimeConfig default_config = {0};
  if (!api->config_open("default", &default_config)) {
    api->finalize();
    return fail("config_open(default)");
  }
  int page_size = 0;
  if (!api->config_get_int(&default_config, "menu/page_size", &page_size)) {
    api->config_close(&default_config);
    api->finalize();
    return fail("config_get_int(default/menu/page_size)");
  }
  api->config_close(&default_config);
  printf("menu/page_size=%d\n", page_size);
  if (page_size != expected_page_size) {
    api->finalize();
    return fail("unexpected menu/page_size");
  }

  RimeConfig squirrel_config = {0};
  if (!api->config_open("squirrel", &squirrel_config)) {
    api->finalize();
    return fail("config_open(squirrel)");
  }
  const char *light =
      api->config_get_cstring(&squirrel_config, "style/color_scheme");
  const char *dark =
      api->config_get_cstring(&squirrel_config, "style/color_scheme_dark");
  const char *layout =
      api->config_get_cstring(&squirrel_config, "style/candidate_list_layout");
  int failed = expect_string(light, expected_light, "light") ||
               expect_string(dark, expected_dark, "dark") ||
               expect_string(layout, expected_layout, "layout");
  if (!failed) {
    failed = expect_string(
        api->config_get_cstring(&squirrel_config, config_key),
        expected_config_value,
        config_key);
  }
  if (!failed && config_key2) {
    failed = expect_string(
        api->config_get_cstring(&squirrel_config, config_key2),
        expected_config_value2,
        config_key2);
  }
  api->config_close(&squirrel_config);
  if (failed) {
    api->finalize();
    return 1;
  }

  RimeSessionId session = api->create_session();
  if (!session) {
    api->finalize();
    return fail("create_session");
  }
  if (!api->select_schema(session, "rime_ice")) {
    api->destroy_session(session);
    api->finalize();
    return fail("select_schema(rime_ice)");
  }
  if (!api->simulate_key_sequence(session, "nihaoma")) {
    api->destroy_session(session);
    api->finalize();
    return fail("simulate_key_sequence(nihaoma)");
  }

  RimeContext_stdbool context = {0};
  RIME_STRUCT_INIT(RimeContext_stdbool, context);
  if (!api->get_context(session, &context)) {
    api->destroy_session(session);
    api->finalize();
    return fail("get_context");
  }
  printf("context_page_size=%d\n", context.menu.page_size);
  printf("num_candidates=%d\n", context.menu.num_candidates);
  int ok = context.menu.page_size == expected_page_size &&
           context.menu.num_candidates == expected_page_size;
  api->free_context(&context);
  api->destroy_session(session);
  api->finalize();
  if (!ok) {
    return fail("unexpected rime_ice candidate page");
  }
  printf("PASS\n");
  return 0;
}
