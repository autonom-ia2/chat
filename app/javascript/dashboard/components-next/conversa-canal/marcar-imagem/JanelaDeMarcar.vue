<script setup>
// Janela "Marcar imagem" (#3328): círculo, seta, risco e texto por cima da imagem
// anexada, antes de enviar. "Pronto" devolve o arquivo marcado e espera a troca do anexo
// terminar; se falhar, a janela continua aberta com as marcas. "Cancelar" não muda nada.
// Enquanto está aberta, colar, arrastar arquivo e atalhos não chegam à conversa de trás.
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  onUnmounted,
  ref,
  shallowRef,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useElementSize, useEventListener } from '@vueuse/core';
import Button from 'next/button/Button.vue';
import Dialog from 'next/dialog/Dialog.vue';
import Icon from 'next/icon/Icon.vue';
import GrupoDeEscolha from './GrupoDeEscolha.vue';
import TeleportWithDirection from 'next/TeleportWithDirection.vue';
import {
  GrandeDemaisParaOAparelho,
  QUALIDADE_MENOR,
  cabeNoAparelho,
  gerarImagemMarcada,
} from './imagemMarcada';
import {
  CORES,
  FERRAMENTAS,
  comecarMarca,
  continuarMarca,
  desenharMarcas,
  foiSoUmToque,
  marcaNoPonto,
  pontoDoTeclado,
  pontoNaImagem,
} from './marcas';

const props = defineProps({
  src: { type: String, required: true },
  nome: { type: String, required: true },
  tipo: { type: String, required: true },
  // Recebe o arquivo marcado e só resolve quando o anexo foi trocado.
  aoSalvar: { type: Function, required: true },
});
const emit = defineEmits(['fechar']);
const { t } = useI18n();

// A imagem com que a janela abriu: a troca do anexo muda a prop antes de fechar.
const origem = props.src;
const FOLGA_DO_TOQUE = 8;
// Imagem pequena (um pedaço de tela) cresce até o dobro, para dar para marcar.
const AUMENTO_MAXIMO = 2;
const ALTURA_DIFICIL = 120;
const LIMITE_DO_TEXTO = 120;

const ICONES = {
  [FERRAMENTAS.CIRCULO]: 'i-lucide-circle',
  [FERRAMENTAS.SETA]: 'i-lucide-arrow-up-right',
  [FERRAMENTAS.CANETA]: 'i-lucide-pencil',
  [FERRAMENTAS.TEXTO]: 'i-lucide-type',
};

const janela = ref(null);
const area = ref(null);
const foto = ref(null);
const tela = ref(null);
const campo = ref(null);
const pergunta = ref(null);

const imagem = ref(null);
// Por que esta imagem não dá para marcar; vazio enquanto dá.
const impedimento = ref('');
const ferramenta = ref(FERRAMENTAS.CIRCULO);
const nomeDaCor = ref(CORES[0].nome);
const marcas = ref([]);
const emAndamento = shallowRef(null);
const lugarDoTexto = ref(null);
const texto = ref('');
const salvando = ref(false);
// O aviso de que não salvou; vazio enquanto está tudo certo.
const falha = ref('');
const aviso = ref('');

const { width: larguraDaArea, height: alturaDaArea } = useElementSize(area);

const ferramentas = computed(() =>
  Object.values(FERRAMENTAS).map(valor => ({
    valor,
    nome: t(`CONVERSA_CANAL.MARCAR.FERRAMENTAS.${valor.toUpperCase()}`),
    icone: ICONES[valor],
  }))
);
const cores = computed(() =>
  CORES.map(cor => ({
    ...cor,
    codigo: cor.valor,
    valor: cor.nome,
    nome: t(`CONVERSA_CANAL.MARCAR.CORES.${cor.nome}`),
  }))
);
const cor = computed(() => CORES.find(({ nome }) => nome === nomeDaCor.value));

const escala = computed(() => {
  if (!imagem.value || !larguraDaArea.value || !alturaDaArea.value) return 0;
  return Math.min(
    larguraDaArea.value / imagem.value.largura,
    alturaDaArea.value / imagem.value.altura,
    AUMENTO_MAXIMO
  );
});
const tamanhoNaTela = computed(() => ({
  width: `${(imagem.value?.largura || 0) * escala.value}px`,
  height: `${(imagem.value?.altura || 0) * escala.value}px`,
}));
// Imagem muito larga no celular em pé: deitar o aparelho aumenta.
const melhorDeLado = computed(
  () =>
    escala.value > 0 &&
    larguraDaArea.value < alturaDaArea.value &&
    imagem.value.altura * escala.value < ALTURA_DIFICIL
);

const escrevendo = computed(() => lugarDoTexto.value !== null);
const textoEmEdicao = computed(() =>
  escrevendo.value && texto.value.trim()
    ? {
        tipo: FERRAMENTAS.TEXTO,
        cor: cor.value,
        ponto: lugarDoTexto.value,
        texto: texto.value.trim(),
      }
    : null
);
const temMarca = computed(
  () => marcas.value.length > 0 || textoEmEdicao.value !== null
);
const instrucao = computed(() => {
  if (salvando.value) return t('CONVERSA_CANAL.MARCAR.INSTRUCAO.SALVANDO');
  if (escrevendo.value) return t('CONVERSA_CANAL.MARCAR.INSTRUCAO.ESCREVENDO');
  return t(`CONVERSA_CANAL.MARCAR.INSTRUCAO.${ferramenta.value.toUpperCase()}`);
});
const nomeDaArea = computed(() =>
  t(`CONVERSA_CANAL.MARCAR.TECLADO.${ferramenta.value.toUpperCase()}`)
);

const desenhar = () => {
  if (!tela.value || !escala.value) return;
  const densidade = window.devicePixelRatio || 1;
  const naTela = escala.value * densidade;
  tela.value.width = Math.round(imagem.value.largura * naTela);
  tela.value.height = Math.round(imagem.value.altura * naTela);
  const contexto = tela.value.getContext('2d');
  contexto.setTransform(naTela, 0, 0, naTela, 0, 0);
  desenharMarcas(
    contexto,
    [...marcas.value, emAndamento.value, textoEmEdicao.value].filter(Boolean),
    imagem.value
  );
};
watch([marcas, emAndamento, textoEmEdicao, escala], desenhar, {
  flush: 'post',
});

// Some o que tinha o foco; a janela fica com ele.
const impedir = async motivo => {
  marcas.value = [];
  impedimento.value = motivo;
  await nextTick();
  janela.value?.focus();
};
const aoAbrirAFoto = () => {
  if (!cabeNoAparelho(foto.value)) {
    impedir(t('CONVERSA_CANAL.MARCAR.GRANDE_DEMAIS'));
    return;
  }
  imagem.value = {
    largura: foto.value.naturalWidth,
    altura: foto.value.naturalHeight,
  };
};

const colocar = marca => {
  marcas.value = [...marcas.value, marca];
  falha.value = '';
  aviso.value = t('CONVERSA_CANAL.MARCAR.AVISO.COLOCADA', {
    marca: t(`CONVERSA_CANAL.MARCAR.FERRAMENTAS.${marca.tipo.toUpperCase()}`),
    n: marcas.value.length,
  });
};

const escreverEm = async ponto => {
  lugarDoTexto.value = ponto;
  await nextTick();
  campo.value?.focus();
};
const largarTexto = () => {
  lugarDoTexto.value = null;
  texto.value = '';
};
const colocarTexto = () => {
  if (textoEmEdicao.value) colocar(textoEmEdicao.value);
  largarTexto();
};
const colocarTextoEVoltar = async () => {
  colocarTexto();
  await nextTick();
  tela.value?.focus();
};
// Trocar a cor no meio do texto não fecha o teclado do celular.
const segurarFocoNoTexto = evento => {
  if (escrevendo.value) evento.preventDefault();
};
const desistirDoTexto = async () => {
  largarTexto();
  await nextTick();
  tela.value?.focus();
};

const desfazer = () => {
  if (!marcas.value.length || salvando.value) return;
  marcas.value = marcas.value.slice(0, -1);
  falha.value = '';
  aviso.value = t('CONVERSA_CANAL.MARCAR.AVISO.DESFEITA', {
    n: marcas.value.length,
  });
};

// Trocar de ferramenta no meio do texto guarda o que já foi escrito.
watch(ferramenta, () => {
  if (escrevendo.value) colocarTexto();
});

let comecouFora = false;
const noLugar = evento =>
  pontoNaImagem(
    { x: evento.clientX, y: evento.clientY },
    tela.value.getBoundingClientRect(),
    imagem.value
  );
const estaFora = ({ clientX, clientY }) => {
  const caixa = tela.value.getBoundingClientRect();
  return (
    clientX < caixa.left ||
    clientX > caixa.right ||
    clientY < caixa.top ||
    clientY > caixa.bottom
  );
};

// Vale a área inteira em volta da imagem: dá para começar o círculo do lado de fora.
const aoApertar = evento => {
  if (!evento.isPrimary || evento.button !== 0) return;
  if (!escala.value || salvando.value) return;
  comecouFora = estaFora(evento);
  if (ferramenta.value === FERRAMENTAS.TEXTO) {
    if (!comecouFora) escreverEm(noLugar(evento));
    return;
  }
  area.value.setPointerCapture(evento.pointerId);
  emAndamento.value = comecarMarca({
    tipo: ferramenta.value,
    cor: cor.value,
    ponto: noLugar(evento),
  });
};
const aoMover = evento => {
  if (!emAndamento.value || !evento.isPrimary) return;
  emAndamento.value = continuarMarca(emAndamento.value, noLugar(evento));
};
const aoSoltar = evento => {
  if (!emAndamento.value || !evento.isPrimary) return;
  const marca = emAndamento.value;
  emAndamento.value = null;
  if (!foiSoUmToque(marca, FOLGA_DO_TOQUE / escala.value)) {
    colocar(marca);
    return;
  }
  if (comecouFora) return;
  colocar(
    marcaNoPonto({
      tipo: marca.tipo,
      cor: marca.cor,
      ponto: noLugar(evento),
      imagem: imagem.value,
    })
  );
};
const aoPerderOToque = () => {
  emAndamento.value = null;
};

const colocarPeloTeclado = () => {
  if (!escala.value || salvando.value) return;
  if (ferramenta.value === FERRAMENTAS.CANETA) {
    aviso.value = t('CONVERSA_CANAL.MARCAR.TECLADO.CANETA');
    return;
  }
  const ponto = pontoDoTeclado(marcas.value.length, imagem.value);
  if (ferramenta.value === FERRAMENTAS.TEXTO) {
    escreverEm(ponto);
    return;
  }
  colocar(
    marcaNoPonto({
      tipo: ferramenta.value,
      cor: cor.value,
      ponto,
      imagem: imagem.value,
    })
  );
};

const pedirParaFechar = () => {
  if (salvando.value) return;
  // No meio do texto, desistir é só do texto.
  if (escrevendo.value) {
    desistirDoTexto();
    return;
  }
  if (temMarca.value) pergunta.value.open();
  else emit('fechar');
};

// O "voltar" do Android repetido fecha a janela sem deixar perguntar: ela reabre e pergunta.
const aoFecharSozinha = () => {
  if (!janela.value) return;
  janela.value.showModal();
  pedirParaFechar();
};

const salvar = async qualidade =>
  props.aoSalvar(
    await gerarImagemMarcada({
      foto: foto.value,
      marcas: marcas.value,
      nome: props.nome,
      tipo: props.tipo,
      qualidade,
    })
  );
const salvarCabendoNoLimite = async () => {
  try {
    await salvar();
  } catch (motivo) {
    if (!motivo?.limite || props.tipo !== 'image/jpeg') throw motivo;
    await salvar(QUALIDADE_MENOR);
  }
};
const aoFalhar = motivo => {
  if (motivo instanceof GrandeDemaisParaOAparelho) {
    impedir(t('CONVERSA_CANAL.MARCAR.GRANDE_DEMAIS'));
    return;
  }
  falha.value = motivo?.limite
    ? t('CONVERSA_CANAL.MARCAR.PASSOU_DO_LIMITE', { limite: motivo.limite })
    : t('CONVERSA_CANAL.MARCAR.FALHOU');
};

const concluir = async () => {
  if (salvando.value) return;
  colocarTexto();
  if (!marcas.value.length) {
    emit('fechar');
    return;
  }
  salvando.value = true;
  falha.value = '';
  try {
    await salvarCabendoNoLimite();
    emit('fechar');
  } catch (motivo) {
    aoFalhar(motivo);
  } finally {
    salvando.value = false;
  }
};

const desfazerPeloTeclado = evento => {
  const desfazendo =
    (evento.ctrlKey || evento.metaKey) &&
    !evento.shiftKey &&
    evento.key.toLowerCase() === 'z';
  if (desfazendo && !escrevendo.value) {
    evento.preventDefault();
    desfazer();
  }
};
const aoTeclar = evento => {
  // Para já aqui: o Esc pode fechar a janela antes de a tecla chegar ao corpo da página.
  evento.stopPropagation();
  if (evento.key === 'Escape') {
    evento.preventDefault();
    pedirParaFechar();
    return;
  }
  // Na pergunta ao Guia, que fica dentro da janela, o Ctrl+Z desfaz o texto.
  if (evento.target.closest('[data-guia-na-tela]')) return;
  desfazerPeloTeclado(evento);
};
// Os atalhos do painel escutam o documento. As teclas da pergunta e as de quando o foco
// ficou solto param no corpo da página.
useEventListener(document.body, 'keydown', evento => {
  evento.stopPropagation();
  if (evento.target === document.body) desfazerPeloTeclado(evento);
});

// Com o foco fora de qualquer campo, colar e arrastar nascem no corpo da página e
// chegariam à caixa de resposta, que escuta o documento inteiro.
const segurar = evento => {
  if (janela.value?.contains(evento.target)) return;
  evento.stopImmediatePropagation();
  evento.preventDefault();
};
['paste', 'dragenter', 'dragover', 'drop'].forEach(nome =>
  useEventListener(window, nome, segurar, { capture: true })
);

// Com o teclado do celular aberto, a janela encolhe para o campo do texto ficar à vista.
const alturaVisivel = ref(null);
const medirAlturaVisivel = () => {
  const visivel = window.visualViewport;
  alturaVisivel.value =
    escrevendo.value && visivel && visivel.height < window.innerHeight
      ? {
          height: `${visivel.height}px`,
          maxHeight: `${visivel.height}px`,
          top: `${visivel.offsetTop}px`,
          bottom: 'auto',
          marginBlock: '0',
        }
      : null;
};
useEventListener(
  () => window.visualViewport,
  ['resize', 'scroll'],
  medirAlturaVisivel
);
watch(escrevendo, medirAlturaVisivel);

let focoAnterior = null;
onMounted(() => {
  focoAnterior = document.activeElement;
  janela.value.showModal();
  janela.value.querySelector('[role="radio"][aria-checked="true"]')?.focus();
});
onBeforeUnmount(() => janela.value?.close());
// Depois que a janela e a pergunta saíram da tela, o foco volta a quem abriu.
onUnmounted(() => {
  if (focoAnterior?.isConnected) focoAnterior.focus();
});
</script>

<!-- Cancelar e Pronto ficam no alto: a ligação que chega aparece abaixo deles (`--topo-da-ligacao`, #4168). -->
<template>
  <TeleportWithDirection>
    <dialog
      ref="janela"
      tabindex="-1"
      aria-labelledby="titulo-marcar-imagem"
      class="[--topo-da-ligacao:calc(4.5rem+env(safe-area-inset-top))] sm:[--topo-da-ligacao:calc(max(1.5rem,(100dvh-var(--guia-embaixo,0px)-52rem)/2)+5rem)] [@media(max-height:30rem)]:![--topo-da-ligacao:3.75rem] fixed inset-x-0 top-0 m-0 w-screen max-w-none h-[calc(100dvh-var(--guia-embaixo,0px))] max-h-none p-0 overflow-hidden outline-none bg-n-solid-1 text-n-slate-12 sm:m-auto sm:inset-0 sm:end-[var(--guia-ao-lado,0px)] sm:bottom-[var(--guia-embaixo,0px)] sm:w-[min(72rem,calc(100vw-var(--guia-ao-lado,0px)-1.5rem))] lg:w-[min(72rem,calc(100vw-var(--guia-ao-lado,0px)-3rem))] sm:h-[min(52rem,calc(100dvh-var(--guia-embaixo,0px)-3rem))] sm:rounded-2xl sm:border sm:border-n-weak sm:shadow-xl [@media(max-height:30rem)]:!w-[calc(100vw-var(--guia-ao-lado,0px))] [@media(max-height:30rem)]:!h-[calc(100dvh-var(--guia-embaixo,0px))] [@media(max-height:30rem)]:!rounded-none [@media(max-height:30rem)]:!border-0 backdrop:bg-modal-backdrop-light dark:backdrop:bg-modal-backdrop-dark"
      :style="alturaVisivel"
      data-janela-de-marcar
      @cancel.prevent="pedirParaFechar"
      @close="aoFecharSozinha"
      @keydown="aoTeclar"
      @paste.stop
      @dragenter.stop.prevent
      @dragover.stop.prevent
      @drop.stop.prevent
    >
      <div
        class="flex flex-col h-full pt-[env(safe-area-inset-top)] pb-[env(safe-area-inset-bottom)]"
      >
        <header
          class="flex items-center gap-2 px-4 py-2 border-b lg:px-5 sm:py-3 [@media(max-height:30rem)]:!py-1 border-n-weak"
        >
          <h2
            id="titulo-marcar-imagem"
            class="flex-1 min-w-0 m-0 text-base font-semibold truncate lg:text-lg"
          >
            {{ t('CONVERSA_CANAL.MARCAR.TITULO') }}
          </h2>
          <Button
            ghost
            slate
            type="button"
            class="!h-11 !px-3 aria-disabled:opacity-50"
            :label="
              impedimento
                ? t('CONVERSA_CANAL.MARCAR.FECHAR')
                : t('CONVERSA_CANAL.MARCAR.CANCELAR')
            "
            :aria-disabled="salvando"
            data-cancelar
            @click="pedirParaFechar"
          />
          <Button
            v-if="!impedimento"
            type="button"
            class="!h-11 !px-3 min-w-20 aria-disabled:opacity-50"
            :variant="escrevendo ? 'faded' : 'solid'"
            :color="escrevendo ? 'slate' : 'blue'"
            :label="
              salvando
                ? t('CONVERSA_CANAL.MARCAR.SALVANDO')
                : t('CONVERSA_CANAL.MARCAR.PRONTO')
            "
            :is-loading="salvando"
            :aria-disabled="salvando"
            data-pronto
            @click="concluir"
          />
        </header>

        <div
          class="flex-1 min-h-0 p-4 bg-n-slate-3 sm:p-6 [@media(max-height:30rem)]:!p-2"
        >
          <p
            v-if="impedimento"
            role="alert"
            class="grid h-full m-0 text-base text-center place-content-center"
          >
            {{ impedimento }}
          </p>
          <div
            v-else
            ref="area"
            class="relative grid w-full h-full select-none touch-none place-content-center"
            :class="
              ferramenta === FERRAMENTAS.TEXTO
                ? 'cursor-text'
                : 'cursor-crosshair'
            "
            data-area-da-imagem
            @mousedown.prevent
            @pointerdown="aoApertar"
            @pointermove="aoMover"
            @pointerup="aoSoltar"
            @pointercancel="aoPerderOToque"
          >
            <div class="relative shadow-md" :style="tamanhoNaTela">
              <img
                ref="foto"
                :src="origem"
                alt=""
                draggable="false"
                class="block max-w-none size-full"
                @load="aoAbrirAFoto"
                @error="impedir(t('CONVERSA_CANAL.MARCAR.NAO_ABRIU'))"
              />
              <canvas
                ref="tela"
                role="button"
                tabindex="0"
                :aria-label="nomeDaArea"
                class="absolute inset-0 outline-none size-full focus-visible:ring-2 focus-visible:ring-n-brand focus-visible:ring-offset-4 focus-visible:ring-offset-n-slate-3"
                @keydown.enter.prevent="colocarPeloTeclado"
                @keydown.space.prevent="colocarPeloTeclado"
              />
            </div>
          </div>
        </div>

        <footer
          v-if="!impedimento"
          class="flex flex-col gap-2 px-2 pt-3 pb-2 border-t lg:px-5 sm:pb-4 [@media(max-height:30rem)]:!pt-1 [@media(max-height:30rem)]:!pb-1 [@media(max-height:30rem)]:!gap-0 border-n-weak"
          :class="escrevendo ? '[@media(max-height:30rem)]:flex-row' : ''"
        >
          <p
            v-if="falha"
            role="alert"
            class="px-3 py-2 m-0 text-sm rounded-lg bg-n-ruby-3 text-n-ruby-11"
            data-falhou
          >
            {{ falha }}
          </p>
          <p
            v-else
            class="px-2 m-0 text-sm text-center text-n-slate-11"
            :class="escrevendo ? '[@media(max-height:30rem)]:hidden' : ''"
          >
            {{ instrucao }}
            <span v-if="melhorDeLado && !escrevendo && !salvando" class="block">
              {{ t('CONVERSA_CANAL.MARCAR.VIRE_O_CELULAR') }}
            </span>
          </p>

          <form
            v-if="escrevendo"
            class="flex items-center w-full max-w-xl gap-2 px-2 mx-auto"
            @submit.prevent="colocarTextoEVoltar"
          >
            <input
              ref="campo"
              v-model="texto"
              type="text"
              enterkeyhint="done"
              autocomplete="off"
              :maxlength="LIMITE_DO_TEXTO"
              :placeholder="t('CONVERSA_CANAL.MARCAR.TEXTO_EXEMPLO')"
              :aria-label="t('CONVERSA_CANAL.MARCAR.TEXTO_CAMPO')"
              class="flex-1 min-w-0 !h-11 !mb-0 !px-3 !text-base !rounded-lg !border !border-n-strong !bg-n-solid-1 !text-n-slate-12 !outline-none focus:!ring-2 focus:!ring-n-brand"
              data-campo-do-texto
            />
            <Button
              type="submit"
              class="!h-11"
              :label="t('CONVERSA_CANAL.MARCAR.TEXTO_COLOCAR')"
              data-colocar-texto
            />
          </form>

          <div
            class="flex flex-col items-center gap-1 sm:flex-row sm:flex-wrap sm:justify-center sm:gap-x-6"
          >
            <div
              v-if="!escrevendo"
              class="flex items-center justify-center w-full gap-1 sm:contents"
            >
              <GrupoDeEscolha
                v-model="ferramenta"
                :rotulo="t('CONVERSA_CANAL.MARCAR.FERRAMENTA')"
                :opcoes="ferramentas"
                :desligado="salvando"
                class="flex gap-1"
              >
                <template #default="{ opcao, escolhida }">
                  <span
                    class="flex flex-col items-center justify-center gap-1 w-16 h-14 rounded-lg text-xs font-medium lg:w-20"
                    :class="
                      escolhida
                        ? 'bg-n-brand/10 text-n-blue-11'
                        : 'text-n-slate-11 [@media(hover:hover)]:hover:bg-n-alpha-2'
                    "
                  >
                    <Icon :icon="opcao.icone" class="size-5" />
                    {{ opcao.nome }}
                  </span>
                </template>
              </GrupoDeEscolha>
              <span class="w-px h-8 mx-1 bg-n-strong sm:hidden" />
              <button
                type="button"
                :aria-disabled="!marcas.length || salvando"
                class="flex flex-col items-center justify-center gap-1 w-16 h-14 p-0 rounded-lg text-xs font-medium lg:w-20 text-n-slate-12 outline-none focus-visible:ring-2 focus-visible:ring-n-brand"
                :class="
                  marcas.length && !salvando
                    ? '[@media(hover:hover)]:hover:bg-n-alpha-2'
                    : 'opacity-40 cursor-default'
                "
                data-desfazer
                @click="desfazer"
              >
                <Icon icon="i-lucide-undo-2" class="size-5" />
                {{ t('CONVERSA_CANAL.MARCAR.DESFAZER') }}
              </button>
            </div>
            <GrupoDeEscolha
              v-model="nomeDaCor"
              :rotulo="t('CONVERSA_CANAL.MARCAR.COR')"
              :opcoes="cores"
              :desligado="salvando"
              class="flex gap-1"
              @mousedown="segurarFocoNoTexto"
            >
              <template #default="{ opcao, escolhida }">
                <span class="grid size-11 place-content-center">
                  <span
                    class="grid border rounded-full size-7 border-n-slate-8 dark:border-n-slate-11 place-content-center ring-offset-2 ring-offset-n-solid-1"
                    :class="escolhida ? 'ring-2 ring-n-slate-12' : ''"
                    :style="{ backgroundColor: opcao.codigo }"
                  >
                    <Icon
                      v-if="escolhida"
                      icon="i-lucide-check"
                      class="size-4"
                      :style="{ color: opcao.contorno }"
                    />
                  </span>
                </span>
              </template>
            </GrupoDeEscolha>
          </div>
        </footer>
        <p role="status" class="sr-only">{{ aviso }}</p>
      </div>
    </dialog>

    <Dialog
      ref="pergunta"
      type="alert"
      width="sm"
      mobile-margin
      :close-on-outside-click="false"
      :title="t('CONVERSA_CANAL.MARCAR.DESCARTAR.TITULO')"
      :description="t('CONVERSA_CANAL.MARCAR.DESCARTAR.TEXTO')"
    >
      <template #footer>
        <div class="flex flex-col w-full gap-2">
          <Button
            type="button"
            class="w-full !h-11"
            :label="t('CONVERSA_CANAL.MARCAR.DESCARTAR.CONTINUAR')"
            data-continuar
            @click="pergunta.close()"
          />
          <Button
            type="button"
            ghost
            ruby
            class="w-full !h-11"
            :label="t('CONVERSA_CANAL.MARCAR.DESCARTAR.CONFIRMAR')"
            data-descartar
            @click="emit('fechar')"
          />
        </div>
      </template>
    </Dialog>
  </TeleportWithDirection>
</template>
