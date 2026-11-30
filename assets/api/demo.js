"use strict";
(() => {
  const $ = (root, selector) => root.querySelector(selector);
  const $$ = (root, selector) => [...root.querySelectorAll(selector)];
  function el(tag, text, cls) {
    const node = document.createElement(tag);
    if (text !== undefined) node.textContent = text;
    if (cls) node.className = cls;
    return node;
  }
  function button(label, action, cls = "native-button") {
    const b = el("button", label, cls); b.type = "button";
    b.addEventListener("click", action); return b;
  }
  function labelInput(label, value, max = 80) {
    const l = el("label", label), input = el("input");
    input.type = "text"; input.maxLength = max; input.value = value; l.append(input);
    return [l, input];
  }
  function selectInput(label, choices, selected) {
    const l = el("label", label), select = el("select");
    for (const v of choices) { const o = el("option", v); o.value = v; select.append(o); }
    select.value = selected; l.append(select); return [l, select];
  }
  function toggleOrder(selected, choice, limit) {
    if (selected.includes(choice)) return selected.filter(x => x !== choice);
    return selected.length < limit ? [...selected, choice] : [...selected];
  }
  function setup(preview) {
    const kind = preview.dataset.demo, panel = $(preview, ".native-demo");
    if (!panel) return;
    const original = panel.cloneNode(true);
    const note = $(preview, ".api-preview-note");
    $(preview, ".api-preview-tag").textContent = "Try it · browser simulation";
    const tools = el("div", undefined, "demo-toolbar");
    panel.before(tools);
    const feedback = el("p", "", "demo-feedback");
    feedback.setAttribute("role", "status");
    panel.after(feedback);
    const trace = el("details", undefined, "demo-trace");
    trace.append(el("summary", "Inspect simulated API state (excerpt)"));
    const traceText = el("pre", "No command sent."); trace.append(traceText);
    preview.insertBefore(trace, note);
    const say = (message, record) => { feedback.textContent = message; if (record !== undefined) traceText.textContent = record; };
    const reset = button("Reset example", () => {
      const fresh = original.cloneNode(true);
      const replacement = preview.cloneNode(false);
      replacement.append(el("p","Rendered result · preview","api-preview-tag"), fresh, note.cloneNode(true));
      preview.replaceWith(replacement); setup(replacement); $(replacement, ".demo-reset").focus();
    }, "demo-reset");
    preview.append(reset);
    function editField() {
      const old = $(panel, ".native-edit"), l = old.parentElement.firstElementChild;
      const input = el("input", undefined, "native-edit"); input.type="text"; input.maxLength=80;
      input.value=old.textContent; input.setAttribute("aria-label", l.textContent); old.replaceWith(input);
      return input;
    }
    function convertButtons(handler) {
      return $$(panel, ".native-button").map(old => {
        const b = button(old.textContent, () => handler(b.textContent), old.className);
        old.replaceWith(b); return b;
      });
    }
    function closable(onOpen) {
      const closed = el("div", undefined, "demo-closed"); closed.hidden=true;
      closed.append(el("p","Panel closed. The example process is still running."),
        button("Open", () => { closed.hidden=true; panel.hidden=false; onOpen(); ( $(panel,"input") || $(panel,"button") )?.focus(); say("Panel reopened; saved values restored.", "Open is handled by the host; no extension command."); }));
      panel.after(closed);
      return () => { panel.hidden=true; closed.hidden=false; $(closed,"button").focus(); say("Panel hidden, not stopped.", "Close is handled by the host; no extension command."); };
    }
    if (["overlay-text","overlay-pair","overlay-divider","overlay-keypair"].includes(kind)) {
      const input=(label,value,max=120)=>{const [l,i]=labelInput(label,value,max);tools.append(l);return i;};
      const select=(label,values,value)=>{const [l,i]=selectInput(label,values,value);tools.append(l);return i;};
      const watch=(items,paint)=>{for(const i of items)i.addEventListener(i.tagName==="SELECT"?"change":"input",paint);paint();};
      if(kind==="overlay-text"){
        const sample=$(panel,"[data-sample]"),t=input("Label","Example status"),st=select("Style",["title","heading","body"],"heading"),al=select("Alignment",["Center","Left"],"Center");
        watch([t,st,al],()=>{sample.textContent=t.value;sample.className=st.value==="body"?"":"native-"+st.value;sample.style.textAlign=al.value.toLowerCase();say("Static manifest text.","Type=text\nText="+t.value+"\nStyle="+st.value+"\nOptions="+al.value);});
      }else if(kind==="overlay-pair"){
        const cells=$$(panel,".native-pair span"),a=input("First cell","Session"),b=input("Second cell","Ready");
        watch([a,b],()=>{cells[0].textContent=a.value;cells[1].textContent=b.value;say("Two equal text lanes.","Type=pair\nText="+a.value+"\nSecondText="+b.value);});
      }else if(kind==="overlay-keypair"){
        const keys=$$(panel,".native-key"),labels=$$(panel,".native-keygroup span:last-child"),a=input("First key","F8"),b=input("Second key","F9"),c=input("First description","Pause",32),d=input("Second description","Refresh",32);
        watch([a,b,c,d],()=>{keys[0].textContent=a.value;keys[1].textContent=b.value;labels[0].textContent=c.value;labels[1].textContent=d.value;say("Read-only key labels; no hotkeys registered.","[OverlayControl1]\nType=keypair\nBind=pause_key\nText="+c.value+"\nSecondBind=refresh_key\nSecondText="+d.value+"\n\n[Text]\npause_key="+a.value+"\nrefresh_key="+b.value+"\n[Tone]\npause_key=active\nrefresh_key=active");});
      }else{
        const rule=$(panel,".native-divider"),gap=input("Gap after divider (0–32)","4",2);gap.type="number";gap.min="0";gap.max="32";
        watch([gap],()=>{const n=Number(gap.value);if(!Number.isInteger(n)||n<0||n>32)return;rule.style.marginBottom=n+"px";say("Space after the divider.","Type=divider\nGap="+n);});
      }
      return;
    }
    if (kind.startsWith("profile-")) {
      const name = $(panel, ".native-heading"), race = kind === "profile-race" ? $(panel,"p") : null;
      const image = $(panel,"img");
      if (name) { const [l,input] = labelInput("Sample character name","Example Character",100); tools.append(l);
        input.addEventListener("input",()=>{name.textContent=input.value;say("Host-provided character name.", "Bind=character_name\nExample value: "+input.value);}); }
      if (race) {const [l,select]=selectInput("Sample saved race",["Dark Elf","Nord","Breton","Argonian","Khajiit"],"Dark Elf");tools.append(l);
        select.addEventListener("change",()=>{race.textContent=select.value;say("Saved profile race (not game-memory detection).","Bind=character_race\nExample value: "+select.value);});}
      if (image) {const [l,input]=labelInput("Portrait size (32–128)","72",3);input.type="number";input.min="32";input.max="128";tools.append(l);
        input.addEventListener("input",()=>{const n=Number(input.value);if(!Number.isInteger(n)||n<32||n>128)return;image.style.width=n+"px";image.style.height=n+"px";say("Host-resolved portrait; size updated.","Type=portrait\nSize="+n);});}
      say("Change the sample value above to see how it renders. Fictional data only."); return;
    }
    if (kind==="monitor") {
      const name=$(panel,".native-heading"), progress=$(panel,"p.tone-active"), status=$(panel,".native-pair span:last-child"), keys=$$(panel,".native-key");
      const [nl,ni]=labelInput("Sample name","Example Character",100), [pl,pi]=labelInput("Pause key label","F8",12), [rl,ri]=labelInput("Refresh key label","F9",12);
      const [sl,si]=selectInput("Session state",["Ready","Paused","Refreshing","LoggingIn","Recovering"],"Ready");
      tools.append(nl,pl,rl,sl);
      const paint=()=>{
        const state=si.value;name.textContent=ni.value;keys[0].textContent=pi.value;keys[1].textContent=ri.value;
        status.textContent=state;status.className=state==="Ready"?"tone-complete":state==="Paused"?"tone-muted":state==="Recovering"?"tone-warning":"tone-active";
        progress.textContent=({Ready:"Monitoring session...",Paused:"Monitoring paused.",Refreshing:"Refreshing status...",LoggingIn:"Waiting for game...",Recovering:"Waiting for recovery..."})[state];
        progress.className=state==="Paused"?"tone-muted":state==="Recovering"?"tone-warning":"tone-active";
        say("The native overlay itself is read-only. These controls simulate extension events.","[Text]\npause_key="+pi.value+"\nrefresh_key="+ri.value+"\nsession_status="+state+"\nprogress="+progress.textContent+"\n\n[Tone]\npause_key=active\nrefresh_key=active\nsession_status="+status.className.slice(5)+"\nprogress="+progress.className.slice(5));
      };
      for(const i of [ni,pi,ri])i.addEventListener("input",paint);si.addEventListener("change",paint);
      tools.append(button("Simulate pause / resume",()=>{si.value=si.value==="Paused"?"Ready":"Paused";paint();},"demo-reset"),
        button("Simulate refresh",()=>{si.value="Refreshing";paint();},"demo-reset"));paint();return;
    }
    if(kind==="tones"){
      const [l,i]=selectInput("Choose tone",["neutral","active","complete","muted","skipped","warning"],"active");
      const [tl,ti]=labelInput("Sample status","Working...",120);tools.append(l,tl);
      const sample=el("p","Working...","tone-active");panel.append(sample);
      const paint=()=>{sample.className="tone-"+i.value;sample.textContent=ti.value;say("Only the text color changes.","[Text]\nprogress="+ti.value+"\n[Tone]\nprogress="+i.value);};
      i.addEventListener("change",paint);ti.addEventListener("input",paint);paint();return;
    }
    if(kind==="ordered"){
      let order=["B","A"];const value=$(panel,".native-edit");let buttons;
      const paint=()=>{value.textContent=order.join(",");for(const b of buttons){const n=order.indexOf(b.textContent);b.classList.toggle("selected",n>=0);b.setAttribute("aria-pressed",String(n>=0));b.disabled=n<0&&order.length>=2;}say("Select up to two choices; click a selected one to remove it.","[Values]\nchoices="+order.join(","));};
      buttons=convertButtons(choice=>{order=toggleOrder(order,choice,2);paint();});paint();return;
    }
    let serial=0, saved="", selection="Green", savedColor="";
    const input=$(panel,".native-edit")?editField():null;if(input)saved=input.value;
    const isGrid=kind==="grid"||kind==="palette", detail=isGrid?$(panel,".native-center p:nth-of-type(2)"):null;
    let buttons, close;
    // Reflect acknowledged feedback inside the mock panel as well as in the
    // inspectable event trace. Grid-only fragments have no panel feedback.
    let message = null;
    if (input) {
      const footer = $$(panel, ".native-actions").at(-1);
      const previous = footer.previousElementSibling;
      if (previous && previous.tagName === "P" && (kind === "body" || kind === "palette")) message = previous;
      else { message = el("p", ""); footer.before(message); }
      message.setAttribute("class", "native-message");
    }
    const respond = (copy, record) => { if(message) message.textContent = copy; say(copy, record); };
    const command=(action,extra="")=>{serial++;return "[Command]\nSerial="+serial+"\nAction="+action+(extra?"\n"+extra:"")+"\n\n[Panel]\nAck="+serial;};
    const paintGrid=()=>{if(!isGrid)return;detail.replaceChildren(document.createTextNode("Select a swatch, then save your settings."),el("br"),document.createTextNode(selection?"Selected color: "+selection:"No color selected"));
      for(const b of buttons){if(["Red","Green","Blue"].includes(b.textContent)){b.classList.toggle("selected",b.textContent===selection);b.setAttribute("aria-pressed",String(b.textContent===selection));}if(b.textContent==="Clear selection")b.disabled=!selection;}};
    buttons=convertButtons(label=>{
      if(label==="Close"||label==="Done"){close();return;}
      if(isGrid&&["Red","Green","Blue","Clear selection"].includes(label)){
        selection=label==="Clear selection"?"":label;paintGrid();
        respond(selection?"Selection updated.":"Selection cleared.",command("event","Field=palette\nEvent="+(selection?"slot"+(["Red","Green","Blue"].indexOf(selection)+1):"footer1"))+"\nMessage="+(selection?"Selection updated.":"Selection cleared."));return;
      }
      if(label==="Preview"){respond("Preview: "+input.value+" (not saved).",command("button","Event=preview\n\n[Values]\ncolor="+input.value));return;}
      if(label==="Save settings"||label==="Apply"){saved=input.value;savedColor=selection;respond("Settings saved.",command("save","\n[Values]\n"+(kind==="custom"||kind==="body"?"color":"title")+"="+saved+(isGrid?"\npalette=":""))+"\nMessage=Saved"+(isGrid?"\n\nSaved color (demo memory): "+(savedColor||"(none)"):""));}
    });
    if(input)close=closable(()=>{input.value=saved;paintGrid();if(message)message.textContent="";});
    if(isGrid)paintGrid();
    if(kind==="grid")say("Click a swatch or clear the selection.");
    else say("Edit the field, try the buttons, or close and reopen the panel.");
  }
  document.querySelectorAll("[data-demo]").forEach(setup);
})();