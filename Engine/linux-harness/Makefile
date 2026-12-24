# Builds exactly ../sources.txt against Mesa GLES3. Three iOS-only files are swapped for their Linux equivalents:
#   src/ios/ma_audio_ios.m -> src/audio/miniaudio/ma_audio_system.c,  include-ios/ -> the system GLES3/gl3.h
#   src/ios/video_ios.m -> src/video/null_video.c
# make OUT=/tmp/bs [SAN=1]        make OUT=/tmp/bs SAN=1 mods   checks extras_pack.c on made-up files
E := ..
OUT ?= /tmp/bs-harness
section = $(shell awk '/^\[/{s=$$0} !/^\[/&&NF&&s=="$(1)"' $(E)/sources.txt)
SRCS := $(patsubst src/ios/video_ios.m,src/video/null_video.c,$(patsubst src/ios/ma_audio_ios.m,src/audio/miniaudio/ma_audio_system.c,$(call section,)))
CFLAGS := -std=gnu17 -g -O2 -ffp-contract=off -Wall -Wno-unused-function -MMD
CFLAGS += $(if $(SAN),-fsanitize=address -fsanitize=undefined -fno-omit-frame-pointer)
CPPFLAGS := $(addprefix -I$(E)/,$(filter-out include-ios,$(call section,[include]))) $(addprefix -D,$(call section,[defines])) -DBS_TOUCH_LOG
LDLIBS := -Wl,--wrap=Runner_step -lEGL -lGLESv2 -lm -lpthread -ldl
OBJS := $(addprefix $(OUT)/,$(addsuffix .o,$(SRCS))) $(OUT)/main.o

$(OUT)/harness: $(OBJS)
	$(CC) $(CFLAGS) $^ -o $@ $(LDLIBS) -Wl,--wrap=Runner_free
mods: $(OUT)/mods_fuzz
	@mkdir -p $(OUT)/mods
	python3 -I mods_sample.py $(OUT)/mods
	$(OUT)/mods_fuzz $(OUT)/mods 20000 1 2>/dev/null
$(OUT)/mods_fuzz: mods_fuzz.c $(filter-out $(OUT)/main.o,$(OBJS))
	$(CC) $(CPPFLAGS) $(CFLAGS) $^ -o $@ $(LDLIBS)
.PHONY: mods
$(OUT)/main.o: main.c
	@mkdir -p $(@D)
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@
$(OUT)/vendor/%.o: $(E)/vendor/%
	@mkdir -p $(@D)
	$(CC) $(CPPFLAGS) $(CFLAGS) -w -c $< -o $@
$(OUT)/src/%.o: $(E)/src/%
	@mkdir -p $(@D)
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@
-include $(OBJS:.o=.d) $(OUT)/mewmew.d

# make OUT=/tmp/bs /tmp/bs/mewmew [SAN=1]: see mewmew.c, which includes extras_mewmew*.c
$(OUT)/mewmew: $(filter-out $(OUT)/main.o %/extras_mewmew.c.o %/extras_mewmew_pck.c.o,$(OBJS)) $(OUT)/mewmew.o
	$(CC) $(CFLAGS) $^ -o $@ $(filter-out -Wl%,$(LDLIBS))
$(OUT)/mewmew.o: mewmew.c
	@mkdir -p $(@D)
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@

# make OUT=/tmp/bs SAN=1 /tmp/bs/builtins: see builtins.c, which brings its own video decoder
$(OUT)/builtins: $(filter-out $(OUT)/main.o %/null_video.c.o,$(OBJS)) $(OUT)/builtins.o
	$(CC) $(CFLAGS) $^ -o $@ $(LDLIBS) -Wl,--wrap=Runner_executeEventForAll
$(OUT)/builtins.o: builtins.c
	@mkdir -p $(@D)
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@
