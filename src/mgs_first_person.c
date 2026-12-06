#include "mgs_first_person.h"

#include <stddef.h>
#include <stdio.h>

static int enabled = 1;
static const void *hidden_objects;
static const char *hidden_first, *hidden_last;
static const void *hidden_part_objects;
static int hidden_part = -1;

void MgsFirstPersonConfigure(int requested)
{
    enabled = requested != 0;
    hidden_objects = NULL;
    hidden_first = hidden_last = NULL;
    hidden_part_objects = NULL;
    hidden_part = -1;
    puts(enabled ? "[native] First-person gameplay view enabled." : "[native] First-person gameplay view disabled.");
}

int MgsFirstPersonEnabled(void)
{
    return enabled;
}

void MgsFirstPersonSetHiddenObjects(const void *objects)
{
    MgsFirstPersonSetHiddenBody(objects, 0);
}

void MgsFirstPersonSetHiddenBody(const void *objects, unsigned bytes)
{
    hidden_objects = enabled ? objects : NULL;
    hidden_first = hidden_objects ? (const char *)hidden_objects : NULL;
    hidden_last = hidden_first ? hidden_first + bytes : NULL;
}

int MgsFirstPersonIsBody(const void *objects)
{
    return objects && objects == hidden_objects;
}

/*
 * The player's body, plus anything whose root matrix lies inside it: held weapons
 * and items hang from the body's hand part and would otherwise float before the eye.
 */
int MgsFirstPersonHidesObjects(const void *objects, const void *root)
{
    const char *matrix = root;

    if (!objects || !hidden_objects)
        return 0;
    if (objects == hidden_objects)
        return 1;
    return matrix && matrix >= hidden_first && matrix < hidden_last;
}

int MgsFirstPersonHidesMatrix(const void *root)
{
    const char *matrix = root;

    return matrix && hidden_first && matrix >= hidden_first && matrix < hidden_last;
}

void MgsFirstPersonSetHiddenPart(const void *objects, int part)
{
    hidden_part_objects = objects;
    hidden_part = objects ? part : -1;
}

int MgsFirstPersonHidesPart(const void *objects, int part)
{
    return objects && objects == hidden_part_objects && part == hidden_part;
}
