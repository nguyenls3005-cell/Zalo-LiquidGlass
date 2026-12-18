// Copyright (c) 2013, Facebook, Inc.
// All rights reserved.
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are met:
//   * Redistributions of source code must retain the above copyright notice,
//     this list of conditions and the following disclaimer.
//   * Redistributions in binary form must reproduce the above copyright notice,
//     this list of conditions and the following disclaimer in the documentation
//     and/or other materials provided with the distribution.
//   * Neither the name Facebook nor the names of its contributors may be used to
//     endorse or promote products derived from this software without specific
//     prior written permission.
//
// Hardened for iOS 15-18+ (strict Mach-O bounds checks, lazy __DATA_CONST vm_protect,
// safe arm64e PAC handling without trapping auth_data, self-image & system exclusion).

#include "fishhook.h"

#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/types.h>
#include <unistd.h>
#include <mach/mach.h>
#include <mach/vm_map.h>
#include <mach/vm_region.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <pthread.h>

#if __has_feature(ptrauth_calls)
#include <ptrauth.h>
#endif

#ifdef __LP64__
typedef struct mach_header_64 mach_header_t;
typedef struct segment_command_64 segment_command_t;
typedef struct section_64 section_t;
typedef struct nlist_64 nlist_t;
#define LC_SEGMENT_ARCH_DEPENDENT LC_SEGMENT_64
#define MH_MAGIC_ARCH_DEPENDENT MH_MAGIC_64
#else
typedef struct mach_header mach_header_t;
typedef struct segment_command segment_command_t;
typedef struct section section_t;
typedef struct nlist nlist_t;
#define LC_SEGMENT_ARCH_DEPENDENT LC_SEGMENT
#define MH_MAGIC_ARCH_DEPENDENT MH_MAGIC
#endif

#ifndef SEG_DATA_CONST
#define SEG_DATA_CONST "__DATA_CONST"
#endif

struct rebindings_entry {
    struct rebinding *rebindings;
    size_t rebindings_nel;
    struct rebindings_entry *next;
};

static struct rebindings_entry *_rebindings_head = NULL;
static pthread_mutex_t _rebindings_mutex = PTHREAD_MUTEX_INITIALIZER;
static const void *_self_image_header = NULL;

static void init_self_image_header(void) {
    if (_self_image_header != NULL) return;
    Dl_info info;
    if (dladdr((const void *)&rebind_symbols, &info) != 0 && info.dli_fbase != NULL) {
        _self_image_header = info.dli_fbase;
    }
}

static int prepend_rebindings(struct rebindings_entry **rebindings_head,
                              struct rebinding rebindings[],
                              size_t nel) {
    if (!rebindings || nel == 0) return -1;
    struct rebindings_entry *new_entry = (struct rebindings_entry *)malloc(sizeof(struct rebindings_entry));
    if (!new_entry) {
        return -1;
    }
    new_entry->rebindings = (struct rebinding *)malloc(sizeof(struct rebinding) * nel);
    if (!new_entry->rebindings) {
        free(new_entry);
        return -1;
    }
    memcpy(new_entry->rebindings, rebindings, sizeof(struct rebinding) * nel);
    new_entry->rebindings_nel = nel;
    new_entry->next = *rebindings_head;
    *rebindings_head = new_entry;
    return 0;
}

static bool get_region_protection(void *sectionStart, vm_prot_t *outProt, vm_prot_t *outMaxProt) {
    if (!sectionStart) return false;
    mach_port_t task = mach_task_self();
    vm_size_t size = 0;
    vm_address_t address = (vm_address_t)sectionStart;
    memory_object_name_t object;
#if __LP64__
    mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT_64;
    vm_region_basic_info_data_64_t info;
    kern_return_t info_ret = vm_region_64(
        task, &address, &size, VM_REGION_BASIC_INFO_64, (vm_region_info_64_t)&info, &count, &object);
#else
    mach_msg_type_number_t count = VM_REGION_BASIC_INFO_COUNT;
    vm_region_basic_info_data_t info;
    kern_return_t info_ret = vm_region(
        task, &address, &size, VM_REGION_BASIC_INFO, (vm_region_info_t)&info, &count, &object);
#endif
    if (info_ret == KERN_SUCCESS) {
        if (outProt) *outProt = info.protection;
        if (outMaxProt) *outMaxProt = info.max_protection;
        return true;
    }
    return false;
}

static bool symbol_matches_bounded(const char *strtab,
                                   uint32_t strsize,
                                   uint32_t offset,
                                   const char *target) {
    if (!strtab || !target || offset >= strsize) return false;
    uint32_t avail = strsize - offset;
    if (avail < 2) return false; // Must have leading '_' + at least 1 char
    const char *sym = strtab + offset;
    if (sym[0] != '_' || sym[1] == '\0') return false;
    size_t targetLen = strlen(target);
    if (targetLen + 2 > (size_t)avail) return false; // '_' + target + '\0'
    return (memcmp(sym + 1, target, targetLen) == 0 && sym[1 + targetLen] == '\0');
}

static void perform_rebinding_with_section(struct rebindings_entry *rebindings,
                                           section_t *section,
                                           intptr_t slide,
                                           nlist_t *symtab,
                                           uint32_t nsyms,
                                           char *strtab,
                                           uint32_t strsize,
                                           uint32_t *indirect_symtab,
                                           uint32_t nindirectsyms) {
    if (!section || !symtab || !strtab || !indirect_symtab) return;
    if (section->size == 0 || nsyms == 0 || strsize == 0 || nindirectsyms == 0) return;
    if (section->reserved1 >= nindirectsyms) return;

    size_t count = (size_t)(section->size / sizeof(void *));
    size_t maxAvail = (size_t)(nindirectsyms - section->reserved1);
    if (count > maxAvail) {
        count = maxAvail;
    }
    if (count == 0) return;

    uint32_t *indirect_symbol_indices = indirect_symtab + section->reserved1;
    uintptr_t bindingsAddr = (uintptr_t)slide + (uintptr_t)section->addr;
    if (bindingsAddr == 0) return;
    void **indirect_symbol_bindings = (void **)bindingsAddr;

    // Pass 1 (Read-Only): Check if this section actually references any target symbol
    // before calling vm_protect on __DATA_CONST pages.
    bool hasAnyMatch = false;
    for (size_t i = 0; i < count && !hasAnyMatch; i++) {
        uint32_t symtab_index = indirect_symbol_indices[i];
        if (symtab_index == INDIRECT_SYMBOL_ABS ||
            symtab_index == INDIRECT_SYMBOL_LOCAL ||
            symtab_index == (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS) ||
            symtab_index >= nsyms) {
            continue;
        }
        uint32_t strtab_offset = symtab[symtab_index].n_un.n_strx;
        if (strtab_offset >= strsize) continue;

        struct rebindings_entry *cur = rebindings;
        while (cur && !hasAnyMatch) {
            for (size_t j = 0; j < cur->rebindings_nel; j++) {
                if (symbol_matches_bounded(strtab, strsize, strtab_offset, cur->rebindings[j].name)) {
                    hasAnyMatch = true;
                    break;
                }
            }
            cur = cur->next;
        }
    }

    if (!hasAnyMatch) {
        return;
    }

    vm_prot_t oldProtection = VM_PROT_READ;
    vm_prot_t maxProtection = VM_PROT_READ;
    bool gotProt = get_region_protection(indirect_symbol_bindings, &oldProtection, &maxProtection);
    bool didUnprotect = false;
    vm_address_t pageStart = (vm_address_t)indirect_symbol_bindings & ~(vm_page_size - 1);
    vm_size_t pageLen = (((vm_address_t)indirect_symbol_bindings + (vm_size_t)section->size) - pageStart + vm_page_size - 1) & ~(vm_page_size - 1);

    if (!gotProt || !(oldProtection & VM_PROT_WRITE)) {
        kern_return_t kr = KERN_FAILURE;
        if (maxProtection & VM_PROT_WRITE) {
            kr = vm_protect(mach_task_self(),
                            pageStart,
                            pageLen,
                            0,
                            VM_PROT_READ | VM_PROT_WRITE);
        }
        if (kr != KERN_SUCCESS) {
            kr = vm_protect(mach_task_self(),
                            pageStart,
                            pageLen,
                            0,
                            VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
        }
        if (kr != KERN_SUCCESS) {
            // Section is hardware/PPL read-only on this OS/device -> skip cleanly without crashing
            return;
        }
        didUnprotect = true;
    }

#if __has_feature(ptrauth_calls)
    const bool isAuthGot = (strncmp(section->sectname, "__auth_got", 10) == 0 ||
                            strncmp(section->sectname, "__auth_ptr", 10) == 0);
#endif

    // Pass 2: Perform verified rebinding
    for (size_t i = 0; i < count; i++) {
        uint32_t symtab_index = indirect_symbol_indices[i];
        if (symtab_index == INDIRECT_SYMBOL_ABS ||
            symtab_index == INDIRECT_SYMBOL_LOCAL ||
            symtab_index == (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS) ||
            symtab_index >= nsyms) {
            continue;
        }
        uint32_t strtab_offset = symtab[symtab_index].n_un.n_strx;
        if (strtab_offset >= strsize) {
            continue;
        }

        struct rebindings_entry *cur = rebindings;
        while (cur) {
            for (size_t j = 0; j < cur->rebindings_nel; j++) {
                if (symbol_matches_bounded(strtab, strsize, strtab_offset, cur->rebindings[j].name)) {
                    void *existing = indirect_symbol_bindings[i];
                    void *replacement = cur->rebindings[j].replacement;
                    if (!replacement) goto symbol_loop;

#if __has_feature(ptrauth_calls)
                    // NEVER call ptrauth_auth_data with ptrauth_key_asia (causes instant PAC trap on arm64e!).
                    // ptrauth_strip never faults; re-sign cleanly with ptrauth_key_function_pointer (disc 0)
                    // for C function pointer calls, and address-diversified IA for __auth_got slots.
                    void *stripped_existing = existing ? ptrauth_strip(existing, ptrauth_key_asia) : NULL;
                    void *stripped_replacement = ptrauth_strip(replacement, ptrauth_key_asia);
                    bool already_replaced = (stripped_existing != NULL && stripped_existing == stripped_replacement);
#else
                    bool already_replaced = (existing == replacement);
#endif
                    if (cur->rebindings[j].replaced != NULL &&
                        *(cur->rebindings[j].replaced) == NULL &&
                        !already_replaced &&
                        existing != NULL) {
#if __has_feature(ptrauth_calls)
                        void *dlSymPtr = dlsym(RTLD_DEFAULT, cur->rebindings[j].name);
                        if (dlSymPtr != NULL) {
                            *(cur->rebindings[j].replaced) = dlSymPtr;
                        } else if (stripped_existing != NULL) {
                            *(cur->rebindings[j].replaced) = ptrauth_sign_unauthenticated(
                                stripped_existing,
                                ptrauth_key_function_pointer,
                                0);
                        }
#else
                        *(cur->rebindings[j].replaced) = existing;
#endif
                    }

                    if (!already_replaced) {
#if __has_feature(ptrauth_calls)
                        if (isAuthGot) {
                            indirect_symbol_bindings[i] = ptrauth_sign_unauthenticated(
                                stripped_replacement,
                                ptrauth_key_asia,
                                &indirect_symbol_bindings[i]);
                        } else {
                            indirect_symbol_bindings[i] = ptrauth_sign_unauthenticated(
                                stripped_replacement,
                                ptrauth_key_function_pointer,
                                0);
                        }
#else
                        indirect_symbol_bindings[i] = replacement;
#endif
                    }
                    goto symbol_loop;
                }
            }
            cur = cur->next;
        }
    symbol_loop:;
    }

    if (didUnprotect && gotProt) {
        vm_protect(mach_task_self(),
                   pageStart,
                   pageLen,
                   0,
                   oldProtection);
    }
}

static void rebind_symbols_for_image(struct rebindings_entry *rebindings,
                                     const struct mach_header *header,
                                     intptr_t slide) {
    if (!header || !rebindings) return;
    if (header->magic != MH_MAGIC_ARCH_DEPENDENT) return;

    // Never rebind our own dylib image to prevent recursive self-hooking
    if (_self_image_header != NULL && (const void *)header == _self_image_header) {
        return;
    }

    Dl_info info;
    if (dladdr(header, &info) == 0) {
        return;
    }

    // Skip dyld shared cache system libraries and developer support images
    if (info.dli_fname != NULL) {
        if (strncmp(info.dli_fname, "/System/", 8) == 0 ||
            strncmp(info.dli_fname, "/usr/lib/", 9) == 0 ||
            strncmp(info.dli_fname, "/Developer/", 11) == 0 ||
            strncmp(info.dli_fname, "/Library/Developer/", 19) == 0) {
            return;
        }
    }

    const mach_header_t *hdr = (const mach_header_t *)header;
    if (hdr->ncmds == 0 || hdr->sizeofcmds == 0) return;

    segment_command_t *linkedit_segment = NULL;
    struct symtab_command *symtab_cmd = NULL;
    struct dysymtab_command *dysymtab_cmd = NULL;

    uintptr_t cmdsStart = (uintptr_t)hdr + sizeof(mach_header_t);
    uintptr_t cmdsEnd = cmdsStart + (uintptr_t)hdr->sizeofcmds;
    uintptr_t cur = cmdsStart;

    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        if (cur + sizeof(struct load_command) > cmdsEnd) return;
        struct load_command *lc = (struct load_command *)cur;
        if (lc->cmdsize < sizeof(struct load_command) || cur + lc->cmdsize > cmdsEnd) return;

        if (lc->cmd == LC_SEGMENT_ARCH_DEPENDENT && lc->cmdsize >= sizeof(segment_command_t)) {
            segment_command_t *seg = (segment_command_t *)cur;
            if (strncmp(seg->segname, SEG_LINKEDIT, 16) == 0) {
                linkedit_segment = seg;
            }
        } else if (lc->cmd == LC_SYMTAB && lc->cmdsize >= sizeof(struct symtab_command)) {
            symtab_cmd = (struct symtab_command *)cur;
        } else if (lc->cmd == LC_DYSYMTAB && lc->cmdsize >= sizeof(struct dysymtab_command)) {
            dysymtab_cmd = (struct dysymtab_command *)cur;
        }
        cur += lc->cmdsize;
    }

    if (!symtab_cmd || !dysymtab_cmd || !linkedit_segment ||
        symtab_cmd->nsyms == 0 || symtab_cmd->strsize == 0 || dysymtab_cmd->nindirectsyms == 0) {
        return;
    }

    // Validate offsets fall within __LINKEDIT file bounds
    if (symtab_cmd->symoff < linkedit_segment->fileoff ||
        symtab_cmd->stroff < linkedit_segment->fileoff ||
        dysymtab_cmd->indirectsymoff < linkedit_segment->fileoff) {
        return;
    }

    uint64_t linkeditEndOff = linkedit_segment->fileoff + linkedit_segment->filesize;
    if ((uint64_t)symtab_cmd->symoff + (uint64_t)symtab_cmd->nsyms * sizeof(nlist_t) > linkeditEndOff ||
        (uint64_t)symtab_cmd->stroff + (uint64_t)symtab_cmd->strsize > linkeditEndOff ||
        (uint64_t)dysymtab_cmd->indirectsymoff + (uint64_t)dysymtab_cmd->nindirectsyms * sizeof(uint32_t) > linkeditEndOff) {
        return;
    }

    uintptr_t linkedit_base = (uintptr_t)slide + (uintptr_t)linkedit_segment->vmaddr - (uintptr_t)linkedit_segment->fileoff;
    nlist_t *symtab = (nlist_t *)(linkedit_base + symtab_cmd->symoff);
    char *strtab = (char *)(linkedit_base + symtab_cmd->stroff);
    uint32_t *indirect_symtab = (uint32_t *)(linkedit_base + dysymtab_cmd->indirectsymoff);

    cur = cmdsStart;
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        struct load_command *lc = (struct load_command *)cur;
        if (lc->cmd == LC_SEGMENT_ARCH_DEPENDENT && lc->cmdsize >= sizeof(segment_command_t)) {
            segment_command_t *seg = (segment_command_t *)cur;
            if (strncmp(seg->segname, SEG_DATA, 16) == 0 ||
                strncmp(seg->segname, SEG_DATA_CONST, 16) == 0) {
                size_t maxSects = (lc->cmdsize - sizeof(segment_command_t)) / sizeof(section_t);
                uint32_t nsects = seg->nsects;
                if ((size_t)nsects > maxSects) nsects = (uint32_t)maxSects;
                section_t *sects = (section_t *)(cur + sizeof(segment_command_t));
                for (uint32_t j = 0; j < nsects; j++) {
                    section_t *sect = &sects[j];
                    uint32_t sectType = sect->flags & SECTION_TYPE;
                    if (sectType == S_LAZY_SYMBOL_POINTERS || sectType == S_NON_LAZY_SYMBOL_POINTERS) {
                        perform_rebinding_with_section(rebindings,
                                                       sect,
                                                       slide,
                                                       symtab,
                                                       symtab_cmd->nsyms,
                                                       strtab,
                                                       symtab_cmd->strsize,
                                                       indirect_symtab,
                                                       dysymtab_cmd->nindirectsyms);
                    }
                }
            }
        }
        cur += lc->cmdsize;
    }
}

static void _rebind_symbols_for_image(const struct mach_header *header, intptr_t slide) {
    pthread_mutex_lock(&_rebindings_mutex);
    struct rebindings_entry *head = _rebindings_head;
    pthread_mutex_unlock(&_rebindings_mutex);
    rebind_symbols_for_image(head, header, slide);
}

int rebind_symbols_image(void *header,
                         intptr_t slide,
                         struct rebinding rebindings[],
                         size_t rebindings_nel) {
    init_self_image_header();
    struct rebindings_entry *rebindings_head = NULL;
    int retval = prepend_rebindings(&rebindings_head, rebindings, rebindings_nel);
    if (retval < 0) return retval;
    rebind_symbols_for_image(rebindings_head, (const struct mach_header *)header, slide);
    if (rebindings_head) {
        free(rebindings_head->rebindings);
        free(rebindings_head);
    }
    return retval;
}

int rebind_symbols(struct rebinding rebindings[], size_t rebindings_nel) {
    init_self_image_header();

    pthread_mutex_lock(&_rebindings_mutex);
    bool isFirst = (_rebindings_head == NULL);
    int retval = prepend_rebindings(&_rebindings_head, rebindings, rebindings_nel);
    struct rebindings_entry *head = _rebindings_head;
    pthread_mutex_unlock(&_rebindings_mutex);

    if (retval < 0) {
        return retval;
    }

    if (isFirst) {
        _dyld_register_func_for_add_image(_rebind_symbols_for_image);
    } else {
        uint32_t c = _dyld_image_count();
        for (uint32_t i = 0; i < c; i++) {
            rebind_symbols_for_image(head, _dyld_get_image_header(i), _dyld_get_image_vmaddr_slide(i));
        }
    }
    return retval;
}
