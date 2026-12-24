// What the interpreter asks extras_assist.c around every script
#ifndef BS_EXTRAS_ASSIST_VM_H
#define BS_EXTRAS_ASSIST_VM_H
#include <stdbool.h>
#include <stdint.h>
#include "vm.h"

typedef struct { int32_t kind; double damage, party[5]; } AssistCall;
bool Assist_enterScript(AssistCall* call, VMContext* ctx, const char* name, Instance* self); // false: skip the script
void Assist_leaveScript(const AssistCall* call, VMContext* ctx, Instance* self, RValue* result);
#endif
