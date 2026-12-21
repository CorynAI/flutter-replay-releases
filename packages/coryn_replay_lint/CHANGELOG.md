# Changelog

## 0.3.0

- Initial analyzer plugin (`analysis_server_plugin`) with six CorynHide privacy lint rules:
  - `coryn_hide_outside_hero` (`ERROR`)
  - `coryn_hide_in_removed_list_item` (`ERROR`)
  - `coryn_hide_in_animated_switch` (`WARNING` / `ERROR` for key+hide race)
  - `coryn_hide_around_copy_source` (`WARNING`)
  - `coryn_hide_image_of_widget` (`WARNING`)
  - `coryn_hide_painted_directly` (`ERROR`)
