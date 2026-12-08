namespace PhraseFlow;

// A confirmation belongs to the recording that was on screen at key-down. Release may arrive
// before decoding finishes; never carry a press to another recording, a history edit or a dialog.
internal sealed class ReviewTap {
    Guid? down, pending;
    internal void Reset(){down=pending=null;}
    internal void Press(Guid? id,bool eligible){Reset();if(eligible)down=id;}
    internal void Release(Guid? current,long milliseconds,bool eligible){
        pending=eligible&&current!=null&&down==current&&milliseconds is >=0 and <=450 ? current:null;
        down=null;
    }
    internal bool Take(Guid? current){bool approved=current!=null&&pending==current;pending=null;return approved;}
}
