const peers = {};
async function answer(index) {
  const {sid, display, sdp} = await (await fetch("/next/"+index)).json();
  const pc = peers[display] = new RTCPeerConnection({iceServers: []});
  pc.ondatachannel = ({channel}) => {
    if (channel.label !== 'input') return;
    pc.input = channel;
    channel.binaryType = 'arraybuffer';
    channel.onmessage = ({data}) => {
      if (!(data instanceof ArrayBuffer)) return;
      const bytes = new Uint8Array(data);
      if (![5, 6].includes(bytes[0])) return;
      const key = new TextDecoder().decode(bytes.slice(4));
      if (!['KeyV', 'KeyQ', 'KeyM', 'KeyW'].includes(key)) return;
      fetch('/key', {method:'POST', body:JSON.stringify([key, bytes[0]])});
    };
  };
  await pc.setRemoteDescription({type:'offer', sdp});
  const canvas = document.createElement('canvas');
  canvas.width = display === 'one' ? 320 : 300;
  canvas.height = 180;
  const c = canvas.getContext('2d');
  let frame = 0;
  setInterval(() => {
    c.fillStyle = ++frame % 2 ? 'red' : 'blue';
    c.fillRect(0, 0, 320, 180);
  }, 80);
  pc.addTrack(canvas.captureStream(12).getVideoTracks()[0]);
  await pc.setLocalDescription(await pc.createAnswer());
  if (pc.iceGatheringState !== 'complete') await new Promise(resolve => {
    pc.onicegatheringstatechange = () => { if (pc.iceGatheringState === 'complete') resolve(); };
  });
  return {sid, display, sdp:pc.localDescription.sdp};
}
Promise.all([answer(1), answer(2)]).then(async answers => {
  for (const id of ['two','one']) {
    const {sid, sdp} = answers.find(a => a.display === id);
    await fetch('/answer/'+sid, {method:'POST', body:sdp});
  }
  for (const index of [3, 4]) {
    const {sid, sdp} = await answer(index);
    await fetch('/answer/'+sid, {method:'POST', body:sdp});
  }
}).catch(error => fetch("/sender-error",{method:"POST",body:String(error)}));
