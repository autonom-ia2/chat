// O áudio toca até o fim, aconteça o que acontecer em volta (#4257). Vale para os tocadores da conversa.
// - Mensagem nova, ✓✓ ou contato atualizado refazem os objetos da lista. O endereço só muda quando o do anexo muda:
//   trocar o `src` faz o navegador voltar a 0 e pausar sem avisar (nenhum evento `pause`).
// - O arquivo é servido por um link que vence em minutos. Quando o navegador precisa do resto depois disso, o Chrome dá
//   erro; o Safari do iPhone finge que o áudio acabou ou, num pulo para a frente, fica parado sem avisar. Nos três casos
//   pedimos um link novo e seguimos do mesmo ponto.
// - Caiu a rede bem nessa hora: esperamos ela voltar. Só espera quem não teve resposta; se o servidor responde e o
//   arquivo, carregado de novo, não toca, o arquivo é que está quebrado.
import { computed, nextTick, onScopeDispose, ref, watch } from 'vue';
import { timeStampAppendedURL } from 'dashboard/helper/URLHelper';

// Diferença, em segundos, para dois pontos do áudio contarem como o mesmo.
const FOLGA = 1;
// Acabou com mais que isto por tocar: não era o fim.
const SOBRA = 0.3;
// Tocando sem sair do lugar por este tempo: empacou.
const EMPACOU_MS = 3000;
// Link pedido há menos que isto não venceu: a rede é que está lenta, e recomeçar só atrasaria.
const LINK_NOVO_MS = 60000;
// Sem rede: pergunta de novo a cada tanto, espera a resposta até tanto, e desiste depois de tanto.
const PERGUNTAR_MS = 3000;
const RESPOSTA_MS = 10000;
const DESISTIR_MS = 60000;

const comCarimbo = url => {
  try {
    return timeStampAppendedURL(url);
  } catch {
    return url;
  }
};

// Qualquer resposta serve, até uma recusa: a pergunta é se há rede até o servidor. `no-cors` porque o arquivo pode
// estar em outro domínio.
const servidorResponde = async (url, signal) => {
  try {
    await fetch(url, {
      method: 'HEAD',
      mode: 'no-cors',
      cache: 'no-store',
      signal,
    });
    return true;
  } catch {
    return false;
  }
};

export const useAudioAteOFim = (player, dataUrl) => {
  const link = computed(dataUrl);
  const endereco = ref(comCarimbo(link.value));
  let pedidoEm = Date.now();
  const tocando = ref(false);
  const atual = ref(0);
  const duracao = ref(0);
  const velocidade = ref(1);

  // Entre pedir o link novo e o áudio carregar: o tempo que o navegador zera não conta.
  let retomando = false;
  // Onde parou da última vez, até voltar a andar. Parou de novo ali: o problema não é o link.
  let parouEm = null;
  // Medindo a duração de um arquivo gravado no navegador (ver aoCarregar).
  let medindo = false;
  let vigia = null;
  // Perguntando pela rede: { parado, noFim, pausaDoNavegador, caiu, pedido, relogio }. `parado`: o áudio só não anda, e
  // pode ser rede lenta; nos outros casos a carga já falhou.
  let espera = null;
  // A última carga já foi feita com o servidor respondendo. Falhou assim: não é a rede.
  let comRede = false;
  // Desde quando falta rede, sem o áudio ter andado: o prazo é um só, mesmo com a rede indo e voltando.
  let semRedeDesde = null;
  // Andou, ou a pessoa mexeu: a próxima queda é outra.
  const esquecerQueda = () => {
    comRede = false;
    semRedeDesde = null;
  };
  // Ficam mais abaixo, mas o que vem antes também precisa delas.
  let aoFalhar = null;
  let vigiar = null;

  const darPlay = async () => {
    const pedido = endereco.value;
    try {
      await player.value?.play();
    } catch (erro) {
      // AbortError é só a pausa no meio do play. Recusa de um endereço já trocado não vale mais, e a de quem espera a
      // rede já foi tratada.
      if (erro?.name === 'AbortError' || pedido !== endereco.value) return;
      if (espera && !espera.parado) return;
      // O Safari recusa o play antes de avisar o erro da carga.
      if (erro?.name === 'NotSupportedError' && retomando) aoFalhar();
      else tocando.value = false;
    }
  };

  const pararEspera = () => {
    clearTimeout(espera?.relogio);
    espera?.pedido?.abort();
    espera = null;
  };
  onScopeDispose(pararEspera);

  const trocarEndereco = async () => {
    pararEspera();
    retomando = true;
    medindo = false;
    endereco.value = comCarimbo(link.value);
    pedidoEm = Date.now();
    await nextTick();
    if (tocando.value) await darPlay();
  };

  const renovar = () => {
    parouEm = atual.value;
    esquecerQueda();
    tocando.value = true;
    return trocarEndereco();
  };

  watch(link, trocarEndereco);

  const pausar = () => {
    pararEspera();
    tocando.value = false;
    player.value?.pause();
  };

  const mudarVelocidade = nova => {
    velocidade.value = nova;
    if (player.value) player.value.playbackRate = nova;
  };

  const terminar = () => {
    tocando.value = false;
    atual.value = 0;
    parouEm = null;
    mudarVelocidade(1);
  };

  const parouSemAndar = () =>
    parouEm !== null && Math.abs(atual.value - parouEm) < FOLGA;

  const perguntarPelaRede = async () => {
    const minha = espera;
    minha.pedido = new AbortController();
    minha.relogio = setTimeout(() => minha.pedido.abort(), RESPOSTA_MS);
    const respondeu = await servidorResponde(
      endereco.value,
      minha.pedido.signal
    );
    if (minha !== espera) return;
    clearTimeout(minha.relogio);
    const passouDaHora = Date.now() - semRedeDesde > DESISTIR_MS;
    if (!respondeu && !passouDaHora) {
      comRede = false;
      minha.caiu = true;
      minha.relogio = setTimeout(perguntarPelaRede, PERGUNTAR_MS);
    } else if (respondeu && minha.parado && !minha.caiu) {
      // Tem rede, só está lenta: recomeçar atrasaria. Um minuto sem andar já é download morto: recomeça uma vez.
      pararEspera();
      if (!passouDaHora) vigiar();
      else if (parouSemAndar()) pausar();
      else renovar();
    } else if (respondeu && !passouDaHora && !comRede) {
      comRede = true;
      trocarEndereco();
    } else {
      pausar();
      if (minha.noFim && comRede) terminar();
    }
  };
  const esperarRede = motivo => {
    pararEspera();
    espera = { ...motivo };
    semRedeDesde ??= Date.now();
    perguntarPelaRede();
  };

  const aoEmpacar = () => {
    if (!tocando.value || espera) return;
    // Vale a idade do link quando o áudio parou: completar um minuto esperando a rede lenta não o vence.
    const linkNovo = (semRedeDesde ?? Date.now()) - pedidoEm < LINK_NOVO_MS;
    if (linkNovo || parouSemAndar()) esperarRede({ parado: true });
    else renovar();
  };
  vigiar = () => {
    clearTimeout(vigia);
    vigia = setTimeout(aoEmpacar, EMPACOU_MS);
  };
  onScopeDispose(() => clearTimeout(vigia));

  const faltaTocar = () => duracao.value - atual.value > SOBRA;

  const irPara = segundos => {
    atual.value = segundos;
    if (espera) semRedeDesde = Date.now();
    else esquecerQueda();
    if (player.value) player.value.currentTime = segundos;
    vigiar();
  };

  const tocar = async () => {
    const el = player.value;
    if (!el) return;
    // Parou no fim falso do Safari: um play ali recomeçaria do zero.
    const noFimFalso = el.ended && atual.value > 0 && faltaTocar();
    if (el.error || noFimFalso) {
      await renovar();
      return;
    }
    parouEm = null;
    esquecerQueda();
    tocando.value = true;
    el.playbackRate = velocidade.value;
    await darPlay();
  };

  const aoCarregar = () => {
    const el = player.value;
    if (!el) return;
    const retomou = retomando;
    retomando = false;
    pararEspera();
    vigiar();
    el.playbackRate = velocidade.value;
    if (Number.isFinite(el.duration)) {
      duracao.value = el.duration;
    } else if (!retomou || !duracao.value) {
      // Arquivo gravado no navegador (WebM/Opus) chega sem duração: pular para o fim faz o navegador calcular, e o
      // primeiro `timeupdate` traz de volta ao ponto.
      medindo = true;
      el.currentTime = Number.MAX_SAFE_INTEGER;
      return;
    }
    if (atual.value) el.currentTime = atual.value;
  };

  const aoAndar = () => {
    const el = player.value;
    // A carga que falhou zera o tempo do navegador: o ponto da pessoa continua valendo.
    if (!el || retomando || el.error) return;
    if (medindo) {
      medindo = false;
      if (Number.isFinite(el.duration)) duracao.value = el.duration;
      el.currentTime = atual.value;
      return;
    }
    if (el.currentTime === atual.value) return;
    const andou = el.currentTime > atual.value;
    atual.value = el.currentTime;
    if (andou && !parouSemAndar()) {
      parouEm = null;
      esquecerQueda();
    }
    if (andou) pararEspera();
    vigiar();
  };

  const aoPausar = () => {
    const el = player.value;
    // O aviso da fonte que falhou não vale: chega com o play da nova já dado (`paused` falso). No fim do arquivo quem
    // decide é o aoAcabar: pode ser o link que venceu.
    if (!el?.paused || el.ended) return;
    if (espera?.pausaDoNavegador) {
      espera.pausaDoNavegador = false;
      return;
    }
    pararEspera();
    esquecerQueda();
    tocando.value = false;
  };

  const aoAcabar = () => {
    if (!player.value) return;
    atual.value = player.value.currentTime;
    if (!faltaTocar()) terminar();
    else if (parouSemAndar()) esperarRede({ noFim: true });
    else renovar();
  };

  aoFalhar = evento => {
    // Já esperando, ou a conversa já saiu da tela.
    if ((espera && !espera.parado) || !player.value) return;
    const falhouAoRetomar = retomando;
    // Medindo, o `currentTime` é o pulo para o fim, não onde a pessoa estava.
    const pontoValido = !retomando && !medindo;
    retomando = false;
    medindo = false;
    // Sem ninguém ouvindo, espera: o próximo play pede o link novo.
    if (!tocando.value) return;
    if (pontoValido) {
      atual.value = player.value?.currentTime || atual.value;
    }
    if (falhouAoRetomar || parouSemAndar()) {
      // Depois de avisar o erro, o Chrome pausa sozinho. O Safari, que chega aqui pela recusa do play, não.
      esperarRede({ pausaDoNavegador: Boolean(evento) });
    } else renovar();
  };

  return {
    endereco,
    tocando,
    atual,
    duracao,
    velocidade,
    tocar,
    pausar,
    irPara,
    mudarVelocidade,
    // Para o v-on do <audio>.
    eventos: {
      loadedmetadata: aoCarregar,
      timeupdate: aoAndar,
      play: () => {
        tocando.value = true;
        vigiar();
      },
      pause: aoPausar,
      ended: aoAcabar,
      error: aoFalhar,
    },
  };
};
