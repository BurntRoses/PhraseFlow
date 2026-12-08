using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.Win32.SafeHandles;
namespace PhraseFlow;

// Swift objects never cross the ABI. Every operation on one kernel runs serially.
internal sealed class Kernel : SafeHandleZeroOrMinusOneIsInvalid {
    const string Lib="PhraseFlowCore.dll";
    [DllImport(Lib, CallingConvention=CallingConvention.Cdecl)] static extern nint pf_core_create([MarshalAs(UnmanagedType.LPUTF8Str)]string vocabulary);
    [DllImport(Lib, CallingConvention=CallingConvention.Cdecl)] static extern nint pf_core_call(Kernel k,[MarshalAs(UnmanagedType.LPUTF8Str)]string json);
    [DllImport(Lib, CallingConvention=CallingConvention.Cdecl)] static extern unsafe nint pf_core_feed(Kernel k,float* samples,int count,int preview);
    [DllImport(Lib, CallingConvention=CallingConvention.Cdecl)] static extern void pf_core_destroy(nint k);
    [DllImport(Lib, CallingConvention=CallingConvention.Cdecl)] static extern void pf_core_free(nint p);
    readonly object gate=new();
    public Kernel():base(true){SetHandle(pf_core_create(Path.Combine(AppContext.BaseDirectory,"Vocabulary")));}
    protected override bool ReleaseHandle(){pf_core_destroy(handle);return true;}
    static JsonObject? Read(nint p){if(p==0)return null;try{var o=JsonNode.Parse(Marshal.PtrToStringUTF8(p)!)!.AsObject();if(o["error"] is {} e)throw new InvalidOperationException(e.ToString());return o;}finally{pf_core_free(p);}}
    internal JsonObject Call(object request){lock(gate)return Read(pf_core_call(this,JsonSerializer.Serialize(request)))??throw new IOException("本地引擎没有返回结果。");}
    internal unsafe JsonObject? Feed(float[] samples,bool preview){lock(gate){fixed(float* p=samples)return Read(pf_core_feed(this,p,samples.Length,preview?1:0));}}
}
