// The contract between Blood and the AppKit shim. Text goes across as UTF-8 bytes with a length,
// and lists of fields end each field with NUL. A call that fills `out` returns the bytes needed
// and copies only when they fit.
#pragma once
#include <stddef.h>
#include <stdint.h>

enum {
    EC_EVENT_QUIT = 0,
    EC_EVENT_COPIED = 1, // something new is on the clipboard: ec_arrival and the reads below
    EC_EVENT_OPEN = 2,   // the tray is opening: show the cards
    EC_EVENT_SEARCH = 3, // ec_event_text
    EC_EVENT_USE = 4,    // ec_event_number is the clip
    EC_EVENT_FORGET = 5, // ec_event_number is the clip
    EC_EVENT_FORGET_ALL = 6,
};

// `testing` uses a clipboard of its own, takes no shortcut, types in no other app and allows the
// ENCORE_DRIVE script.
void ec_app_init(int32_t testing);
int32_t ec_next_event(void);
uint64_t ec_event_number(void);
size_t ec_event_text(uint8_t *out, size_t out_len);

// Makes the folder if needed, readable by this user only and left out of Time Machine. 1 = ok.
int32_t ec_private_folder(const uint8_t *path, size_t path_len);
int64_t ec_now_seconds(void);
int32_t ec_delete_file(const uint8_t *path, size_t path_len);

// The clipboard as it was when it changed. Copies that apps mark as secret or passing never arrive.
// "files\0picture\0link\0text\0" as 0 or 1, then "app name\0app id\0".
size_t ec_arrival(uint8_t *out, size_t out_len);
size_t ec_arrival_text(uint8_t *out, size_t out_len);
size_t ec_arrival_files(uint8_t *out, size_t out_len);
// Writes the picture as PNG. "bytes\0sha256\0", or 0 bytes when it cannot.
size_t ec_arrival_picture(const uint8_t *path, size_t path_len, uint8_t *out, size_t out_len);

// Putting things back. 1 = ok. These do not cause EC_EVENT_COPIED.
int32_t ec_put_text(const uint8_t *text, size_t text_len);
int32_t ec_put_files(const uint8_t *paths, size_t paths_len);
int32_t ec_put_picture(const uint8_t *path, size_t path_len);

// The tray. "message\0" (shown when there are no cards), then "id\0kind\0body\0app\0age\0" for each.
// The body is the text to show, the path of a picture, or the paths of files.
void ec_show_cards(const uint8_t *text, size_t text_len);
// Closes the tray and pastes into the app in front or, without permission to, says to press ⌘V.
void ec_paste(void);
// The clip in use cannot be put back: says so and leaves the tray open.
void ec_refuse(const uint8_t *text, size_t text_len);
