<script setup>
// #3467 — a galeria de fotos e vídeos da conversa, no lugar da GalleryView do Chatwoot (que fica intacta).
// No celular: Fechar sempre à vista (44 px), zoom e girar no menu "Mais" com o nome de cada ação, abrir os dedos e
// dois toques para aumentar, arrastar para o lado para passar, e o voltar do Android fecha a galeria. Tocar fora
// da foto só fecha no computador. Foto que não abre mostra o porquê e "Tentar de novo". Data no idioma e no fuso
// da conta. Baixar por link direto: o bucket não tem CORS e o fetch do downloadFile falha em produção (#1702).
// Camada própria em vez da woot-modal: ela fecha a galeria no Esc mesmo com o menu aberto e não prende o foco.
import { ref, computed, nextTick, onMounted, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { OnClickOutside } from '@vueuse/components';

import { useAlert } from 'dashboard/composables';
import { useStoreGetters } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { useKeyboardEvents } from 'dashboard/composables/useKeyboardEvents';
import { useImageZoom } from 'dashboard/composables/useImageZoom';
import { fusoDaConta } from 'dashboard/helper/fusoDaConta';

import NextButton from 'dashboard/components-next/button/Button.vue';
import Avatar from 'next/avatar/Avatar.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TeleportWithDirection from 'dashboard/components-next/TeleportWithDirection.vue';
import { dataEHoraDaMensagem, idiomaDoPainel } from '../dataDaConversa';
import { baixarPeloLink } from '../midia/enderecoParaBaixar';
import { useVoltarFechaPainel } from '../busca/useVoltarFechaPainel';
import { useToqueNaFoto } from './useToqueNaFoto';

const props = defineProps({
  attachment: { type: Object, required: true },
  allAttachments: { type: Array, required: true },
  autoPlay: { type: Boolean, default: false },
});

const emit = defineEmits(['close']);
const show = defineModel('show', { type: Boolean, default: false });

const { t, locale } = useI18n();
const getters = useStoreGetters();
const { currentAccount } = useAccount();

const TIPOS = {
  IMAGE: 'image',
  VIDEO: 'video',
  IG_REEL: 'ig_reel',
  AUDIO: 'audio',
};
const TIPOS_ACEITOS = Object.values(TIPOS);
const TELA_GRANDE = '(min-width: 768px)';

const anexo = ref({});
// Pelo id do anexo: um e-mail traz vários anexos na mesma mensagem, e o message_id abriria sempre o primeiro.
const mesmoAnexo = (a, b) =>
  a.id && b.id ? a.id === b.id : a.message_id === b.message_id;
const indice = ref(
  Math.max(
    props.allAttachments.findIndex(item => mesmoAnexo(item, props.attachment)),
    0
  )
);
const menuAberto = ref(false);
// carregando | pronta | falhou
const estado = ref('carregando');
const tentativa = ref(0);

const janela = useTemplateRef('janela');
const botaoFechar = useTemplateRef('botaoFechar');
const listaDoMenu = useTemplateRef('listaDoMenu');
const area = useTemplateRef('area');
const imageRef = useTemplateRef('imageRef');
const {
  imageWrapperStyle,
  imageStyle,
  onRotate,
  activeImageRotation,
  onZoom,
  onDoubleClickZoomImage,
  onWheelImageZoom,
  onMouseMove,
  onMouseLeave,
  resetZoomAndRotation,
} = useImageZoom(imageRef);

const ehImagem = computed(() => anexo.value.file_type === TIPOS.IMAGE);
const ehVideo = computed(() =>
  [TIPOS.VIDEO, TIPOS.IG_REEL].includes(anexo.value.file_type)
);
const ehAudio = computed(() => anexo.value.file_type === TIPOS.AUDIO);
const temVarias = computed(() => props.allAttachments.length > 1);
const temAnterior = computed(() => temVarias.value && indice.value > 0);
const temProxima = computed(
  () => temVarias.value && indice.value < props.allAttachments.length - 1
);

const quem = computed(() => {
  const remetente = anexo.value.sender || props.attachment.sender || {};
  const eu = getters.getCurrentUser.value?.id === remetente.id;
  return {
    nome: eu
      ? t('CONVERSA_CANAL.GALERIA.VOCE')
      : remetente.name || remetente.available_name || '',
    foto: remetente.thumbnail || remetente.avatar_url || '',
  };
});

const quando = computed(() => {
  const criadaEm = anexo.value.created_at;
  if (!criadaEm) return '';
  return dataEHoraDaMensagem(
    criadaEm,
    fusoDaConta(currentAccount.value),
    idiomaDoPainel(locale.value)
  );
});

const descricao = computed(() =>
  t('CONVERSA_CANAL.GALERIA.DESCRICAO', {
    nome: quem.value.nome,
    data: quando.value,
  })
);

const nomeDoArquivo = computed(() => {
  const nome = (anexo.value.data_url || '').split('?')[0].split('/').pop();
  try {
    return nome ? decodeURIComponent(nome) : '';
  } catch {
    return nome;
  }
});

// Áudio sem cache do navegador (Chatwoot #7062), calculado uma vez por anexo: no template, cada nova
// renderização recarregaria o áudio.
const enderecoDoAudio = computed(() => {
  const url = anexo.value.data_url || '';
  return `${url}${url.includes('?') ? '&' : '?'}t=${Date.now()}`;
});

const falha = computed(() =>
  ehVideo.value
    ? {
        titulo: t('CONVERSA_CANAL.GALERIA.FALHOU_VIDEO'),
        dica: t('CONVERSA_CANAL.GALERIA.FALHOU_VIDEO_DICA'),
      }
    : {
        titulo: t('CONVERSA_CANAL.GALERIA.FALHOU_FOTO'),
        dica: t('CONVERSA_CANAL.GALERIA.FALHOU_FOTO_DICA'),
      }
);

const mostrar = item => {
  if (!item || !TIPOS_ACEITOS.includes(item.file_type)) return;
  anexo.value = item;
  estado.value = item.file_type === TIPOS.AUDIO ? 'pronta' : 'carregando';
};

const irPara = novo => {
  const item = props.allAttachments[novo];
  if (!item) return;
  indice.value = novo;
  mostrar(item);
  resetZoomAndRotation();
};

const toque = useToqueNaFoto({
  area,
  passar: passo => irPara(indice.value + passo),
});
// Outra foto começa no tamanho normal.
watch(indice, toque.voltarAoNormal);

const tentarDeNovo = () => {
  estado.value = 'carregando';
  tentativa.value += 1;
};

// O voltar do Android fecha a galeria e deixa a pessoa na conversa.
const { sair } = useVoltarFechaPainel(
  show,
  () => emit('close'),
  'galeriaDaConversa'
);
let fechando = false;
const fechar = async () => {
  if (fechando) return;
  fechando = true;
  menuAberto.value = false;
  await sair();
  show.value = false;
  emit('close');
};

// No celular quase toda a tela fica fora da foto: errar a seta por pouco não pode fechar a galeria.
const tocarFora = () => {
  if (window.matchMedia(TELA_GRANDE).matches) fechar();
};

const baixar = () => {
  menuAberto.value = false;
  if (!navigator.onLine) {
    useAlert(t('CONVERSA_CANAL.GALERIA.SEM_INTERNET'));
    return;
  }
  baixarPeloLink({ url: anexo.value.data_url, nome: nomeDoArquivo.value });
  useAlert(t('CONVERSA_CANAL.GALERIA.BAIXANDO'));
};

const duploClique = evento => {
  if (!toque.veioDoDedo()) onDoubleClickZoomImage(evento);
};

const girar = sentido => {
  toque.voltarAoNormal();
  onRotate(sentido);
};

// Aumentar e afastar deixam o menu aberto (a pessoa costuma tocar várias vezes); o resto fecha.
const acoesDoMenu = computed(() => [
  {
    chave: 'baixar',
    rotulo: t('CONVERSA_CANAL.GALERIA.BAIXAR'),
    icone: 'i-lucide-download',
    fazer: baixar,
  },
  {
    chave: 'aproximar',
    rotulo: t('CONVERSA_CANAL.GALERIA.APROXIMAR'),
    icone: 'i-lucide-zoom-in',
    fazer: toque.aproximar,
    ficaAberto: true,
  },
  {
    chave: 'afastar',
    rotulo: t('CONVERSA_CANAL.GALERIA.AFASTAR'),
    icone: 'i-lucide-zoom-out',
    fazer: toque.afastar,
    ficaAberto: true,
  },
  {
    chave: 'girar_esquerda',
    rotulo: t('CONVERSA_CANAL.GALERIA.GIRAR_ESQUERDA'),
    icone: 'i-lucide-rotate-ccw',
    fazer: () => girar('counter-clockwise'),
  },
  {
    chave: 'girar_direita',
    rotulo: t('CONVERSA_CANAL.GALERIA.GIRAR_DIREITA'),
    icone: 'i-lucide-rotate-cw',
    fazer: () => girar('clockwise'),
  },
]);

const acoesDoComputador = computed(() => [
  {
    chave: 'aproximar',
    rotulo: t('CONVERSA_CANAL.GALERIA.APROXIMAR'),
    icone: 'i-lucide-zoom-in',
    fazer: () => onZoom(0.5),
  },
  {
    chave: 'afastar',
    rotulo: t('CONVERSA_CANAL.GALERIA.AFASTAR'),
    icone: 'i-lucide-zoom-out',
    fazer: () => onZoom(-0.5),
  },
  {
    chave: 'girar_esquerda',
    rotulo: t('CONVERSA_CANAL.GALERIA.GIRAR_ESQUERDA'),
    icone: 'i-lucide-rotate-ccw',
    fazer: () => onRotate('counter-clockwise'),
  },
  {
    chave: 'girar_direita',
    rotulo: t('CONVERSA_CANAL.GALERIA.GIRAR_DIREITA'),
    icone: 'i-lucide-rotate-cw',
    fazer: () => onRotate('clockwise'),
  },
]);

const fazerDoMenu = acao => {
  acao.fazer();
  if (!acao.ficaAberto) menuAberto.value = false;
};

const itensDoMenu = () => [
  ...(listaDoMenu.value?.querySelectorAll('[role="menuitem"]') || []),
];

watch(menuAberto, async aberto => {
  if (!aberto) return;
  await nextTick();
  itensDoMenu()[0]?.focus();
});

const andarNoMenu = passo => {
  const itens = itensDoMenu();
  const atual = itens.indexOf(document.activeElement);
  itens[(atual + passo + itens.length) % itens.length]?.focus();
};

// Tab e Shift+Tab ficam dentro da galeria, como numa janela.
const prenderFoco = evento => {
  const focaveis = [
    ...(janela.value?.querySelectorAll(
      'button:not([disabled]), video, audio, [tabindex]:not([tabindex="-1"])'
    ) || []),
  ];
  if (!focaveis.length) return;
  const primeiro = focaveis[0];
  const ultimo = focaveis[focaveis.length - 1];
  if (evento.shiftKey && document.activeElement === primeiro) {
    evento.preventDefault();
    ultimo.focus();
  } else if (!evento.shiftKey && document.activeElement === ultimo) {
    evento.preventDefault();
    primeiro.focus();
  }
};

useKeyboardEvents({
  // Com o menu aberto, o Esc fecha só o menu.
  Escape: {
    action: () => {
      if (menuAberto.value) menuAberto.value = false;
      else fechar();
    },
  },
  ArrowLeft: { action: () => irPara(indice.value - 1) },
  ArrowRight: { action: () => irPara(indice.value + 1) },
});

onMounted(async () => {
  mostrar(props.attachment);
  // O foco entra na galeria (leitor de tela e teclado). No computador vai para o Fechar; no celular, para a
  // própria janela, porque a dica do Fechar cobriria a barra.
  await nextTick();
  if (window.matchMedia(TELA_GRANDE).matches) botaoFechar.value?.$el?.focus();
  else janela.value?.focus();
});
</script>

<template>
  <TeleportWithDirection to="body">
    <div
      v-if="show"
      ref="janela"
      role="dialog"
      aria-modal="true"
      tabindex="-1"
      :aria-label="descricao"
      class="fixed inset-0 z-[9990] flex flex-col overflow-hidden select-none outline-none bg-n-background skip-context-menu"
      @click="tocarFora"
      @keydown.tab="prenderFoco"
    >
      <header
        class="z-20 flex items-center justify-between w-full h-16 gap-1 py-2 border-b ps-4 pe-2 md:px-6 md:gap-2 bg-n-background border-n-weak"
        @click.stop
      >
        <div class="flex items-center min-w-0 gap-2">
          <Avatar
            v-if="quem.foto"
            :name="quem.nome"
            :src="quem.foto"
            :size="36"
            rounded-full
            class="shrink-0"
          />
          <div class="flex flex-col min-w-0">
            <span
              class="text-base font-medium leading-5 truncate text-n-slate-12"
            >
              {{ quem.nome }}
            </span>
            <span class="text-sm truncate text-n-slate-11">
              {{ quando }}
            </span>
          </div>
        </div>

        <div class="flex items-center gap-1 shrink-0">
          <template v-if="ehImagem">
            <NextButton
              v-for="acao in acoesDoComputador"
              :key="acao.chave"
              v-tooltip.bottom="acao.rotulo"
              :icon="acao.icone"
              :aria-label="acao.rotulo"
              slate
              ghost
              class="!hidden md:!inline-flex"
              @click="acao.fazer"
            />
            <OnClickOutside
              class="relative md:hidden"
              @trigger="menuAberto = false"
            >
              <NextButton
                icon="i-lucide-ellipsis-vertical"
                :aria-label="t('CONVERSA_CANAL.GALERIA.MAIS')"
                aria-haspopup="menu"
                :aria-expanded="menuAberto"
                slate
                ghost
                class="!size-11"
                @click="menuAberto = !menuAberto"
              />
              <ul
                v-if="menuAberto"
                ref="listaDoMenu"
                role="menu"
                class="absolute z-30 flex flex-col p-1 mt-1 list-none rounded-xl shadow-lg end-0 top-full w-60 bg-n-alpha-3 backdrop-blur-[100px] outline outline-1 outline-n-container"
                @keydown.down.prevent="andarNoMenu(1)"
                @keydown.up.prevent="andarNoMenu(-1)"
              >
                <li v-for="acao in acoesDoMenu" :key="acao.chave">
                  <button
                    type="button"
                    role="menuitem"
                    class="flex items-center w-full gap-3 px-3 text-base rounded-lg min-h-11 text-n-slate-12 hover:bg-n-alpha-1 focus-visible:bg-n-alpha-1 active:bg-n-alpha-2"
                    @click="fazerDoMenu(acao)"
                  >
                    <span :class="acao.icone" class="size-5 shrink-0" />
                    {{ acao.rotulo }}
                  </button>
                </li>
              </ul>
            </OnClickOutside>
          </template>
          <NextButton
            v-tooltip.bottom="t('CONVERSA_CANAL.GALERIA.BAIXAR')"
            icon="i-lucide-download"
            :aria-label="t('CONVERSA_CANAL.GALERIA.BAIXAR')"
            slate
            ghost
            class="max-md:!size-11"
            @click="baixar"
          />
          <NextButton
            ref="botaoFechar"
            v-tooltip.bottom="{
              content: t('CONVERSA_CANAL.GALERIA.FECHAR'),
              triggers: ['hover'],
            }"
            icon="i-lucide-x"
            :aria-label="t('CONVERSA_CANAL.GALERIA.FECHAR')"
            slate
            ghost
            class="max-md:!size-11"
            @click="fechar"
          />
        </div>
      </header>

      <main class="relative flex items-stretch flex-1 min-h-0 overflow-hidden">
        <div
          class="absolute inset-y-0 z-10 flex items-center justify-center pointer-events-none w-14 start-0 md:static md:w-20 md:shrink-0"
        >
          <NextButton
            v-if="temAnterior"
            v-tooltip.right="t('CONVERSA_CANAL.GALERIA.ANTERIOR')"
            icon="ltr:i-lucide-chevron-left rtl:i-lucide-chevron-right"
            :aria-label="t('CONVERSA_CANAL.GALERIA.ANTERIOR')"
            slate
            class="pointer-events-auto !size-11 md:!size-12 !rounded-full !bg-n-solid-2 shadow-md outline outline-1 outline-n-weak"
            @click.stop="irPara(indice - 1)"
          />
        </div>

        <div
          ref="area"
          class="relative flex items-center justify-center flex-1 overflow-hidden touch-none"
          @pointerdown="
            ehImagem && estado === 'pronta' && toque.aoEncostar($event)
          "
          @pointermove="toque.aoMover"
          @pointerup="toque.aoSoltar"
          @pointercancel="toque.aoCancelar"
        >
          <div
            v-if="ehImagem && estado !== 'falhou'"
            :style="toque.estiloDoToque.value"
            class="flex items-center justify-center size-full"
          >
            <div
              :style="imageWrapperStyle"
              class="flex items-center justify-center origin-center"
              :class="{
                'w-[calc(100dvh-8rem)] h-[calc(100dvw-7rem)]':
                  activeImageRotation % 180 !== 0,
                'size-full': activeImageRotation % 180 === 0,
              }"
            >
              <img
                ref="imageRef"
                :key="`${anexo.id || anexo.message_id}-${tentativa}`"
                :src="anexo.data_url"
                :alt="descricao"
                :style="imageStyle"
                draggable="false"
                class="object-contain max-w-full max-h-full duration-100 ease-in-out transform select-none"
                :class="{ 'opacity-0': estado === 'carregando' }"
                @load="estado = 'pronta'"
                @error="estado = 'falhou'"
                @click.stop
                @dblclick.stop="duploClique"
                @wheel.prevent.stop="onWheelImageZoom"
                @mousemove="onMouseMove"
                @mouseleave="onMouseLeave"
              />
            </div>
          </div>

          <video
            v-if="ehVideo && estado !== 'falhou'"
            :key="`${anexo.id || anexo.message_id}-${tentativa}`"
            :src="anexo.data_url"
            controls
            playsInline
            :autoplay="autoPlay"
            class="object-contain max-w-full max-h-full"
            @loadedmetadata="estado = 'pronta'"
            @error="estado = 'falhou'"
            @click.stop
          />

          <audio
            v-if="ehAudio"
            :key="anexo.id || anexo.message_id"
            controls
            :autoplay="autoPlay"
            class="w-full max-w-md"
            @click.stop
          >
            <source :src="enderecoDoAudio" />
          </audio>

          <div
            v-if="estado === 'carregando'"
            class="absolute inset-0 flex items-center justify-center pointer-events-none text-n-slate-11"
            role="status"
            :aria-label="t('CONVERSA_CANAL.GALERIA.CARREGANDO')"
          >
            <Spinner :size="32" />
          </div>

          <div
            v-if="estado === 'falhou'"
            class="flex flex-col items-center max-w-xs gap-3 px-6 text-center"
            role="alert"
            @click.stop
          >
            <span class="i-lucide-image-off size-10 text-n-slate-10" />
            <p class="m-0 text-base font-medium text-n-slate-12">
              {{ falha.titulo }}
            </p>
            <p class="m-0 text-sm text-n-slate-11">{{ falha.dica }}</p>
            <NextButton
              :label="t('CONVERSA_CANAL.GALERIA.TENTAR_DE_NOVO')"
              icon="i-lucide-refresh-cw"
              class="mt-1 max-md:!h-11"
              @click="tentarDeNovo"
            />
          </div>
        </div>

        <div
          class="absolute inset-y-0 z-10 flex items-center justify-center pointer-events-none w-14 end-0 md:static md:w-20 md:shrink-0"
        >
          <NextButton
            v-if="temProxima"
            v-tooltip.left="t('CONVERSA_CANAL.GALERIA.PROXIMA')"
            icon="ltr:i-lucide-chevron-right rtl:i-lucide-chevron-left"
            :aria-label="t('CONVERSA_CANAL.GALERIA.PROXIMA')"
            slate
            class="pointer-events-auto !size-11 md:!size-12 !rounded-full !bg-n-solid-2 shadow-md outline outline-1 outline-n-weak"
            @click.stop="irPara(indice + 1)"
          />
        </div>
      </main>

      <footer
        v-if="temVarias"
        class="z-10 flex items-center justify-center h-12 border-t border-n-weak"
        @click.stop
      >
        <span
          class="px-3 py-1 text-sm font-medium rounded-md bg-n-slate-3 text-n-slate-12"
        >
          {{
            t('CONVERSA_CANAL.GALERIA.CONTADOR', {
              atual: indice + 1,
              total: allAttachments.length,
            })
          }}
        </span>
      </footer>
    </div>
  </TeleportWithDirection>
</template>
