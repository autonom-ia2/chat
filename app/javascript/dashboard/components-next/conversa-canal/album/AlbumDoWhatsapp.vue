<script setup>
// Álbum no balão com a cara do WhatsApp (#1702): fotos e vídeos mandados juntos num
// mosaico só. 2 lado a lado; 3 = uma grande em cima e duas embaixo; 4 em grade 2x2;
// mais de 4, a grade 2x2 com "+N" escurecido sobre a 4ª. Cada quadro é um botão que
// abre a galeria naquele item. A hora e os tiques ficam no canto, por cima do mosaico;
// com legenda, a legenda vem embaixo do mosaico e a hora no fim dela, como no app.
// Citação de um item do álbum rola até o quadro dele e o destaca por um instante.
// Chegando (#1831): o balão já aparece com "Recebendo fotos…" e quadros reservados, que
// as fotos preenchem sem tirar nenhum quadro do lugar (quadrosDoAlbum). Do WAHA, a
// grade fica no tamanho anunciado também depois: o que não chegou diz "Não chegou".
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useTimeoutFn } from '@vueuse/core';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import FormattedContent from '../../message/bubbles/Text/FormattedContent.vue';
import BaseBubble from '../../message/bubbles/Base.vue';
import GaleriaDaConversa from 'dashboard/components-next/conversa-canal/galeria/GaleriaDaConversa.vue';
import { useSnakeCase } from 'dashboard/composables/useTransformKeys';
import {
  provideMessageContext,
  useMessageContext,
} from '../../message/provider.js';
import { ATTACHMENT_TYPES, MESSAGE_VARIANTS } from '../../message/constants';
import {
  FORMAS,
  atributosDoAlbum,
  formaDoQuadro,
  legendasDoAlbum,
  quadrosDoAlbum,
  tiqueDoAlbum,
} from './agruparAlbuns';
import { useTextoDoGrupo } from '../nomeNoGrupo';
import {
  useAlbumDaMensagem,
  useAlbumEmQuadrados,
  useAnunciadoDoAlbum,
  useChegadaDoAlbum,
} from './useAlbuns';

const { t } = useI18n();
const contexto = useMessageContext();
const { filteredCurrentChatAttachments } = contexto;
// O balão é o 1º item; os outros vêm da lista de mensagens (useAlbunsDaConversa).
const album = useAlbumDaMensagem(contexto.id);
const itens = computed(() => album.value || []);
const chegada = useChegadaDoAlbum(contexto.id);
const emQuadrados = useAlbumEmQuadrados(contexto.id);
const anunciados = useAnunciadoDoAlbum(contexto.id);

// A hora é a do último item e o tique é o do item mais atrasado, como no app. As
// reações de todos os itens aparecem juntas no selo do álbum. Quando o balão é o do
// marcador (não suportada: o da Cloud chegando sem foto, o do WAHA sempre), ganha a cor
// de mensagem do cliente.
provideMessageContext({
  ...contexto,
  variant: computed(() =>
    chegada.value?.noMarcador || anunciados.value
      ? MESSAGE_VARIANTS.USER
      : contexto.variant.value
  ),
  createdAt: computed(
    () => itens.value.at(-1)?.createdAt ?? contexto.createdAt.value
  ),
  status: computed(() => tiqueDoAlbum(itens.value)),
  contentAttributes: computed(() => atributosDoAlbum(itens.value)),
});

const textoDoGrupo = useTextoDoGrupo();
const legendas = computed(() =>
  legendasDoAlbum(
    itens.value.map(item => ({ ...item, content: textoDoGrupo(item) }))
  )
);
// Lido uma vez pelo balão (Base.vue): com legenda, a hora sai de cima da foto.
const nomeDoBalao = legendas.value.length ? 'album-legenda' : 'album';

// Citação de um item: a conversa rola até o quadro (id "message<id>") e ele pisca.
const DESTAQUE_EM_MS = 1500;
const destacado = ref(null);
const { start: apagarDestaque } = useTimeoutFn(
  () => {
    destacado.value = null;
  },
  DESTAQUE_EM_MS,
  { immediate: false }
);
useEmitter(BUS_EVENTS.SCROLL_TO_MESSAGE, ({ messageId } = {}) => {
  if (!itens.value.some(item => item.id === messageId)) return;
  destacado.value = messageId;
  apagarDestaque();
});
// O 1º item já tem o id no balão da mensagem; os outros ganham no quadro.
const idDoQuadro = (item, posicao) =>
  posicao === 0 ? undefined : `message${item.id}`;

const mosaico = computed(() =>
  quadrosDoAlbum(itens.value, {
    emQuadrados: emQuadrados.value,
    chegando: !!chegada.value,
    esperados: anunciados.value,
  })
);
// Com a contagem do WAHA, o total é o anunciado.
const total = computed(() =>
  Math.max(anunciados.value ?? 0, itens.value.length)
);
const rotuloDoGrupo = computed(() =>
  chegada.value && !anunciados.value
    ? t('CONVERSA_CANAL.ALBUM.ROTULO_CHEGANDO', { n: itens.value.length })
    : t('CONVERSA_CANAL.ALBUM.ROTULO', { total: total.value })
);

// Classes literais por forma (o Tailwind só gera o que lê no .vue). Em quadrados
// (álbum da Cloud): o próximo entra no fim e ninguém se mexe.
const CLASSE_DA_FORMA = {
  [FORMAS.QUADRADO]: 'aspect-square',
  [FORMAS.ALTO]: 'aspect-[3/4]',
  [FORMAS.LARGO]: 'col-span-2 aspect-[2/1]',
};
const formato = posicao =>
  CLASSE_DA_FORMA[formaDoQuadro(mosaico.value, posicao)];
// Vaga do WAHA com a janela fechada: a foto ou o vídeo não chegou.
const naoChegou = computed(() => Boolean(anunciados.value && !chegada.value));

const anexo = item => item.attachments[0];
const ehVideo = item => anexo(item).fileType === ATTACHMENT_TYPES.VIDEO;
const temMais = posicao =>
  mosaico.value.escondidos > 0 && posicao === mosaico.value.quadros.length - 1;

const rotulo = (item, posicao) => {
  if (temMais(posicao)) {
    return t('CONVERSA_CANAL.ALBUM.MAIS', { n: mosaico.value.escondidos });
  }
  const valores = { n: posicao + 1, total: total.value };
  if (!item && naoChegou.value) {
    return t('CONVERSA_CANAL.ALBUM.VAGA_NAO_CHEGOU', valores);
  }
  if (!item && anunciados.value) {
    return t('CONVERSA_CANAL.ALBUM.VAGA', valores);
  }
  if (!item) return t('CONVERSA_CANAL.ALBUM.VAGA_SEM_TOTAL');
  return ehVideo(item)
    ? t('CONVERSA_CANAL.ALBUM.VIDEO', valores)
    : t('CONVERSA_CANAL.ALBUM.FOTO', valores);
};

const aberto = ref(null);
const galeriaAberta = computed({
  get: () => !!aberto.value,
  set: valor => {
    if (!valor) aberto.value = null;
  },
});
</script>

<template>
  <BaseBubble class="!p-[3px]" :data-bubble-name="nomeDoBalao">
    <div class="relative">
      <div
        class="grid grid-cols-2 gap-[3px] w-[330px] max-w-full rounded-[8px] overflow-hidden"
        role="group"
        :aria-label="rotuloDoGrupo"
        :aria-busy="chegada ? 'true' : undefined"
        data-album-do-whatsapp
        :data-album-chegando="chegada ? 'true' : undefined"
      >
        <template
          v-for="(item, posicao) in mosaico.quadros"
          :key="item ? item.id : `vaga-${posicao}`"
        >
          <div
            v-if="!item"
            role="img"
            class="relative grid place-content-center overflow-hidden bg-[#000]/10 dark:bg-white/10"
            :class="[formato(posicao), naoChegou ? '' : 'animate-pulse']"
            :aria-label="rotulo(item, posicao)"
            data-quadro-reservado
          >
            <span
              v-if="!temMais(posicao) && naoChegou"
              class="px-2 text-center text-[13px] leading-[17px] text-[#000]/60 dark:text-white/60"
              aria-hidden="true"
              data-nao-chegou
            >
              {{ t('CONVERSA_CANAL.ALBUM.NAO_CHEGOU') }}
            </span>
            <span
              v-else-if="!temMais(posicao)"
              class="i-ph-image size-8 text-[#000]/25 dark:text-white/25"
              aria-hidden="true"
            />
            <span
              v-else
              class="absolute inset-0 grid place-content-center bg-[#000]/50 text-white text-[26px] font-medium"
              aria-hidden="true"
            >
              {{
                t('CONVERSA_CANAL.ALBUM.MAIS_CURTO', { n: mosaico.escondidos })
              }}
            </span>
          </div>
          <button
            v-else
            :id="idDoQuadro(item, posicao)"
            type="button"
            class="relative block p-0 overflow-hidden bg-[#000]/10 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-[#25D366]"
            :class="[
              formato(posicao),
              destacado === item.id
                ? 'outline outline-[3px] -outline-offset-[3px] outline-[#25D366]'
                : '',
            ]"
            :aria-label="rotulo(item, posicao)"
            data-quadro-do-album
            @click="aberto = anexo(item)"
          >
            <video
              v-if="ehVideo(item)"
              class="block size-full object-cover skip-context-menu"
              preload="metadata"
              muted
              playsinline
              :src="`${anexo(item).dataUrl}#t=0.1`"
            />
            <img
              v-else
              class="block size-full object-cover skip-context-menu"
              alt=""
              :src="anexo(item).dataUrl"
            />
            <span
              v-if="ehVideo(item) && !temMais(posicao)"
              class="absolute inset-0 m-auto grid place-content-center size-11 rounded-full bg-[#000]/45 text-white pointer-events-none"
              aria-hidden="true"
            >
              <span class="i-ph-play-fill size-5 ms-0.5" />
            </span>
            <span
              v-if="temMais(posicao)"
              class="absolute inset-0 grid place-content-center bg-[#000]/50 text-white text-[26px] font-medium pointer-events-none"
              aria-hidden="true"
            >
              {{
                t('CONVERSA_CANAL.ALBUM.MAIS_CURTO', { n: mosaico.escondidos })
              }}
            </span>
          </button>
        </template>
      </div>
      <p
        v-if="chegada"
        class="absolute start-1.5 bottom-1.5 m-0 flex items-center gap-1 rounded-full bg-[#000]/55 px-2 py-0.5 text-[12px] leading-[16px] text-white pointer-events-none"
        role="status"
        data-recebendo-fotos
      >
        <span
          class="i-ph-circle-notch size-3.5 animate-spin"
          aria-hidden="true"
        />
        {{ t('CONVERSA_CANAL.ALBUM.RECEBENDO') }}
      </p>
    </div>
    <div
      v-if="legendas.length"
      class="w-[330px] max-w-full px-1.5 pt-1.5 text-[14.2px] leading-[19px]"
      data-legenda-do-album
    >
      <FormattedContent
        v-for="legenda in legendas"
        :key="legenda.id"
        :content="legenda.texto"
      />
    </div>
  </BaseBubble>
  <GaleriaDaConversa
    v-if="aberto"
    v-model:show="galeriaAberta"
    :attachment="useSnakeCase(aberto)"
    :all-attachments="filteredCurrentChatAttachments"
    @close="aberto = null"
  />
</template>
