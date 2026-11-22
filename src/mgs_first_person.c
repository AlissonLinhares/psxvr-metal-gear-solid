#include "mgs_first_person.h"

#include <stddef.h>
#include <stdio.h>

static int enabled = 1;
static const void *hidden_objects;

void MgsFirstPersonConfigure(int requested)
{
    enabled = requested != 0;
    hidden_objects = NULL;
    puts(enabled ? "[native] First-person gameplay view enabled." : "[native] First-person gameplay view disabled.");
}

int MgsFirstPersonEnabled(void)
{
    return enabled;
}

void MgsFirstPersonSetHiddenObjects(const void *objects)
{
    hidden_objects = enabled ? objects : NULL;
}

int MgsFirstPersonHidesObjects(const void *objects)
{
    return objects && objects == hidden_objects;
}
