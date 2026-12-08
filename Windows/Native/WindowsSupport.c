#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <bcrypt.h>
#include <icu.h>
#include <stdlib.h>
#include "WindowsSupport.h"
int pf_readable(const char *path) {
    int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,NULL,0); if(!n)return 0;
    WCHAR *w=calloc(n,sizeof(WCHAR)); if(!w)return 0;
    MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,path,-1,w,n);
    DWORD a=GetFileAttributesW(w); free(w); return a!=INVALID_FILE_ATTRIBUTES && !(a&FILE_ATTRIBUTE_DIRECTORY);
}
int pf_word_ranges(const uint16_t *text,int len,int32_t *pairs) {
    UErrorCode status=U_ZERO_ERROR; UBreakIterator *it=ubrk_open(UBRK_WORD,"zh_CN",(const UChar*)text,len,&status);
    if(U_FAILURE(status)||!it)return 0;
    int n=0,begin=ubrk_first(it),end;
    while((end=ubrk_next(it))!=UBRK_DONE){if(ubrk_getRuleStatus(it)>=UBRK_WORD_NONE_LIMIT){pairs[2*n]=begin;pairs[2*n+1]=end;n++;}begin=end;}
    ubrk_close(it);return n;
}
int pf_digest(const uint8_t *bytes,int len,uint8_t *out){
    BCRYPT_ALG_HANDLE h; if(BCryptOpenAlgorithmProvider(&h,BCRYPT_SHA256_ALGORITHM,NULL,0)<0)return 0;
    NTSTATUS n=BCryptHash(h,NULL,0,(PUCHAR)bytes,len,out,32);BCryptCloseAlgorithmProvider(h,0);return n>=0;
}
int pf_gb18030(const uint8_t *bytes,int n,uint16_t *dest,int capacity){
    return MultiByteToWideChar(54936,MB_ERR_INVALID_CHARS,(LPCCH)bytes,n,(WCHAR *)dest,capacity);
}
