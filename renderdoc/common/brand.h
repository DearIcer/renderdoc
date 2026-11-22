/******************************************************************************
 * The MIT License (MIT)
 *
 * Copyright (c) 2015-2026 Baldur Karlsson
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 * THE SOFTWARE.
 ******************************************************************************/

#pragma once

// Single place that decides what this build calls itself on disk.
//
// RD_BRAND_NAME / RD_BRAND_ALLOW_NET are injected as bare tokens by
// util/ac_harden/ac_harden.props so they can be stringized here without
// needing escaped quotes on the compiler command line.

#ifndef RD_BRAND_NAME
#define RD_BRAND_NAME rdhelper
#endif

#ifndef RD_BRAND_ALLOW_NET
#define RD_BRAND_ALLOW_NET 1
#endif

#define RD_STR2(x) #x
#define RD_STR(x) RD_STR2(x)

// "rdhelper" (or whatever /p:RD_BRAND=... set) as a string literal
#define RD_BRAND_STRING RD_STR(RD_BRAND_NAME)

// directory name under %TEMP% / %APPDATA% for captures, logs and settings
#define RD_BRAND_DIR RD_BRAND_STRING

// capture file extension without the dot
#define RD_BRAND_CAPTURE_EXT RD_BRAND_STRING "cap"

// 1 when this build may talk to the network at all (update checks, analytics,
// bug reporting). Off in every hardened build.
#define RD_ALLOW_NETWORK (RD_BRAND_ALLOW_NET)

// 1 when built as the hardened "survives an anti-cheat" variant
#ifdef RDOC_AC_HARDENED
#define RD_AC_BUILD 1
#else
#define RD_AC_BUILD 0
#endif
