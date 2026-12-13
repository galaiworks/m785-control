#ifndef M785_NATIVE_HID_H
#define M785_NATIVE_HID_H
#include <stdint.h>
#include <CoreFoundation/CoreFoundation.h>
// 公開IOKit APIを、対象1serviceと追従速度1プロパティだけへ制限する。
// 0=成功、1=列挙成功かつID明確不在、2=取得失敗、3=未対応、4=競合、5=書込/読戻し失敗。
int m785_pointer_read(uint64_t registry_id, int64_t *index, int *linear);
int m785_pointer_compare_set(uint64_t registry_id, int64_t expected, int64_t desired);
// OSへ接続せず型の境界を検査できる純粋関数。
int m785_pointer_parse_mode(CFTypeRef client_value, CFTypeRef registry_value, int *mode);
int m785_pointer_parse_index(CFTypeRef value, int64_t *index);
#endif
