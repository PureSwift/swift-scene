// SPDX-FileCopyrightText: 2025 Erin Catto
// SPDX-License-Identifier: MIT

// Box3D's src/physics_world.c debug drawing, for the tests: the layout of its file-local
// DrawContext, measured in wrapper_draw_d.c.

#pragma once

// sizeof, _Alignof and the offset of `draw` of physics_world.c's DrawContext.
int b3x_DrawContextSize( void );
int b3x_DrawContextAlignment( void );
int b3x_DrawContextDrawOffset( void );
