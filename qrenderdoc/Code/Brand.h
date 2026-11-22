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

#include <QCoreApplication>
#include <QDir>
#include <QGuiApplication>
#include <QStandardPaths>
#include <QString>

// Single place that decides what this build calls itself.
//
// RD_BRAND_NAME / RD_BRAND_ALLOW_NET are injected as bare tokens by
// util/ac_harden/ac_harden.props (build with /p:RD_BRAND=... /p:RDOC_AC=1), so
// they are stringized here instead of needing escaped quotes on the command
// line. With no properties passed the brand falls back to "rdhelper", i.e.
// today's behaviour.
//
// Everything user-visible or system-visible - window title, %APPDATA% directory,
// QSettings keys, capture directory, log file names - is derived from Name(),
// so one rename covers the whole GUI.

#ifndef RD_BRAND_NAME
#define RD_BRAND_NAME rdhelper
#endif

#ifndef RD_BRAND_ALLOW_NET
#define RD_BRAND_ALLOW_NET 1
#endif

#define RD_BRAND_STR2(x) #x
#define RD_BRAND_STR(x) RD_BRAND_STR2(x)

namespace Brand
{
// display and on-disk name of this build, e.g. "rdhelper"
inline QString Name()
{
  return QString::fromLatin1(RD_BRAND_STR(RD_BRAND_NAME));
}

// capture files produced by this build carry <name>cap instead of rdc, so a
// stray file on disk does not name the tool. Old .rdc files still open.
inline QString CaptureExtension()
{
  return Name() + QStringLiteral("cap");
}

// false in hardened builds: no analytics, no update check, no bug report upload
inline bool AllowNetwork()
{
  return RD_BRAND_ALLOW_NET != 0;
}

// The GUI's own "inject into process" entry point uses CreateRemoteThread,
// which is the loudest thing we could possibly do inside a protected process.
// Hardened builds attach through "<brand>cmd ac-launch" instead, so the menu
// entry is removed rather than left as a trap.
inline bool AllowGuiInject()
{
#if defined(RDOC_AC_HARDENED)
  return false;
#else
  return true;
#endif
}

// per-user directory for settings, extensions and analytics state
inline QString DataDir()
{
  QString path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
  if(path.isEmpty())
    path = QDir::homePath() + QStringLiteral("/.") + Name();
  return path;
}

// directory captures are written to when the user has not picked one
inline QString DefaultCaptureDir()
{
  return QDir(QDir::tempPath()).absoluteFilePath(Name() + QStringLiteral("-cap"));
}

// Must be called after the QApplication is constructed: Qt derives the
// application name from argv[0], which is the executable name, and
// QStandardPaths/QSettings lookups follow it.
inline void ApplyIdentity()
{
  const QString name = Name();

  QCoreApplication::setApplicationName(name);
  QCoreApplication::setOrganizationName(name);
  QCoreApplication::setOrganizationDomain(QStringLiteral("localhost"));
  QGuiApplication::setApplicationDisplayName(name);
  QGuiApplication::setDesktopFileName(name);
}
};    // namespace Brand
