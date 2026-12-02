// SPDX-License-Identifier: MIT
// The settings page's library (lib/dips: dips.c, dipscard.c), built as one
// of the plugin's own files, as jrzip.c builds swzip.c: test/host/build.sh
// builds every .c in src/ and only the SDK files it names.
//
// DIPS_NO_CREATE: the plugin has too little RAM left for fsro's fs_create()
// and the writing it brings (lib/dips/dipscard.h: 14 to 20 KB in the
// plugins measured), so it writes only into a dkongjr.dip that's there. The
// menu makes it from firmware 1.14 (USES dips in CMakeLists.txt); under an
// older menu the page says a change isn't saved. Set here, not in
// CMakeLists.txt, so the Mac's tests build it the same way.
#define DIPS_NO_CREATE 1
#include "dips/dips.c"
#include "dips/dipscard.c"
