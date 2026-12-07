// #3467 — a foto da galeria no celular responde ao dedo como no WhatsApp: abrir os dedos aumenta, arrastar move a
// foto aumentada, dois toques alternam entre 2,5x (no ponto tocado) e o tamanho normal, e arrastar para o lado com a
// foto no tamanho normal passa para a próxima. O painel trava o zoom da página (user-scalable=0), então o zoom é
// daqui. Só toque: o mouse segue com o zoom de sempre (roda e duplo clique).
import { computed, ref } from 'vue';

const MINIMO = 1;
const MAXIMO = 4;
const NO_DUPLO_TOQUE = 2.5;
const PASSO = 0.5;
const INTERVALO_DO_DUPLO_TOQUE = 300;
const ARRASTE_PARA_PASSAR = 60;

const limitar = (valor, minimo, maximo) =>
  Math.min(maximo, Math.max(minimo, valor));
const distancia = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);

export const useToqueNaFoto = ({ area, passar }) => {
  const escala = ref(MINIMO);
  const deslocamento = ref({ x: 0, y: 0 });
  const dedos = new Map();
  let inicio = null;
  let ultimoToque = null;
  let ultimoTipo = '';

  // Até onde a foto aumentada pode andar sem sair toda da tela.
  const prender = ({ x, y }, comEscala = escala.value) => {
    const caixa = area.value?.getBoundingClientRect();
    if (!caixa) return { x, y };
    const folgaX = ((comEscala - 1) * caixa.width) / 2;
    const folgaY = ((comEscala - 1) * caixa.height) / 2;
    return {
      x: limitar(x, -folgaX, folgaX),
      y: limitar(y, -folgaY, folgaY),
    };
  };

  // Aumenta mantendo parado o ponto tocado (em coordenadas da tela).
  const aumentarEm = (novaEscala, ponto) => {
    const nova = limitar(novaEscala, MINIMO, MAXIMO);
    const caixa = area.value?.getBoundingClientRect();
    if (!caixa || !ponto || nova === MINIMO) {
      escala.value = nova;
      deslocamento.value = prender(
        nova === MINIMO ? { x: 0, y: 0 } : deslocamento.value,
        nova
      );
      return;
    }
    const centroX = caixa.left + caixa.width / 2;
    const centroY = caixa.top + caixa.height / 2;
    const fator = nova / escala.value;
    const atual = deslocamento.value;
    escala.value = nova;
    deslocamento.value = prender({
      x: (ponto.x - centroX) * (1 - fator) + atual.x * fator,
      y: (ponto.y - centroY) * (1 - fator) + atual.y * fator,
    });
  };

  const aproximar = () => aumentarEm(escala.value + PASSO);
  const afastar = () => aumentarEm(escala.value - PASSO);
  const voltarAoNormal = () => {
    escala.value = MINIMO;
    deslocamento.value = { x: 0, y: 0 };
  };

  // O navegador também manda dblclick depois de dois toques: quem usa o zoom do mouse pergunta antes.
  const veioDoDedo = () => ultimoTipo === 'touch';

  // Árabe e hebraico: a próxima foto fica à esquerda, como nas setas.
  const sentido = () => (area.value?.closest?.('[dir="rtl"]') ? -1 : 1);

  const aoEncostar = evento => {
    ultimoTipo = evento.pointerType;
    if (evento.pointerType !== 'touch') return;
    evento.currentTarget.setPointerCapture?.(evento.pointerId);
    dedos.set(evento.pointerId, { x: evento.clientX, y: evento.clientY });
    const [a, b] = [...dedos.values()];
    inicio = {
      escala: escala.value,
      deslocamento: { ...deslocamento.value },
      ponto: { ...a },
      distancia: b ? distancia(a, b) : 0,
      centro: b ? { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 } : null,
      moveu: false,
    };
  };

  const aoMover = evento => {
    if (!dedos.has(evento.pointerId) || !inicio) return;
    dedos.set(evento.pointerId, { x: evento.clientX, y: evento.clientY });
    const [a, b] = [...dedos.values()];
    if (b && inicio.distancia) {
      inicio.moveu = true;
      escala.value = limitar(
        (inicio.escala * distancia(a, b)) / inicio.distancia,
        MINIMO,
        MAXIMO
      );
      deslocamento.value = prender(inicio.deslocamento);
      return;
    }
    const dx = a.x - inicio.ponto.x;
    const dy = a.y - inicio.ponto.y;
    if (Math.hypot(dx, dy) > 8) inicio.moveu = true;
    if (escala.value > MINIMO) {
      deslocamento.value = prender({
        x: inicio.deslocamento.x + dx,
        y: inicio.deslocamento.y + dy,
      });
    }
  };

  const aoSoltar = evento => {
    if (!dedos.has(evento.pointerId)) return;
    const ponto = dedos.get(evento.pointerId);
    dedos.delete(evento.pointerId);
    if (!inicio) return;

    const dx = ponto.x - inicio.ponto.x;
    const dy = ponto.y - inicio.ponto.y;
    // Pinça não vira toque nem arraste, nem quando os dedos saem um de cada vez.
    const eraPinca = Boolean(inicio.distancia || inicio.multitoque);
    if (
      !eraPinca &&
      escala.value === MINIMO &&
      Math.abs(dx) > ARRASTE_PARA_PASSAR &&
      Math.abs(dx) > Math.abs(dy)
    ) {
      passar((dx < 0 ? 1 : -1) * sentido());
    } else if (!eraPinca && !inicio.moveu) {
      const agora = Date.now();
      if (ultimoToque && agora - ultimoToque < INTERVALO_DO_DUPLO_TOQUE) {
        if (escala.value > MINIMO) voltarAoNormal();
        else aumentarEm(NO_DUPLO_TOQUE, ponto);
        ultimoToque = null;
      } else {
        ultimoToque = agora;
      }
    }
    if (escala.value < 1.05) voltarAoNormal();

    // Sobrou um dedo: ele segue movendo a foto a partir de onde está, sem salto.
    const [resto] = [...dedos.values()];
    inicio = resto
      ? {
          escala: escala.value,
          deslocamento: { ...deslocamento.value },
          ponto: { ...resto },
          distancia: 0,
          centro: null,
          moveu: true,
          multitoque: true,
        }
      : null;
  };

  // O sistema tomou o toque (gesto de voltar, notificação): esquece o gesto, sem avaliar.
  const aoCancelar = evento => {
    dedos.delete(evento.pointerId);
    if (!dedos.size) inicio = null;
  };

  const estiloDoToque = computed(() => ({
    transform: `translate(${deslocamento.value.x}px, ${deslocamento.value.y}px) scale(${escala.value})`,
  }));

  return {
    escala,
    estiloDoToque,
    aproximar,
    afastar,
    voltarAoNormal,
    aoEncostar,
    aoMover,
    aoSoltar,
    aoCancelar,
    veioDoDedo,
  };
};
