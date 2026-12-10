<script setup>
// #3408 — uma mensagem achada pela lupa da conversa: quando, quem mandou e o trecho com a palavra destacada, como no
// WhatsApp Web. Ao tocar, a conversa vai até ela (o painel avisa quem cuida da rolagem).
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { fusoDaConta } from 'dashboard/helper/fusoDaConta';
import { useTextoDoGrupo } from 'dashboard/components-next/conversa-canal/nomeNoGrupo';
import {
  diaDaMensagem,
  horaDaMensagem,
  idiomaDoPainel,
  rotuloDoDia,
} from 'dashboard/components-next/conversa-canal/dataDaConversa';
import { primeiroNome } from 'dashboard/components-next/Conversation/ListaDeConversas/prefixoDoRemetente';
import { useRelogioDaLista } from 'dashboard/components-next/Conversation/ListaDeConversas/useRelogioDaLista';
import { trechoComDestaque } from 'dashboard/components-next/Conversation/ListaDeConversas/busca/buscaDaLista';

const props = defineProps({
  mensagem: { type: Object, required: true },
  busca: { type: String, required: true },
  atual: { type: Boolean, default: false },
  nomeDoContato: { type: String, default: '' },
});

const emit = defineEmits(['ir']);

const ENTRADA = 0;
const QUEM = 'font-medium text-n-slate-12 me-1';
const MARCA = 'rounded-sm bg-n-amber-4 text-n-slate-12';

const { t, locale } = useI18n();
const agora = useRelogioDaLista();
const eu = useMapGetter('getCurrentUser');
const contaId = useMapGetter('getCurrentAccountId');
const contaPorId = useMapGetter('accounts/getAccount');
const fuso = computed(() => fusoDaConta(contaPorId.value?.(contaId.value)));
const textoDoGrupo = useTextoDoGrupo({ textoPuro: true });
const textoNaTela = computed(() => textoDoGrupo(props.mensagem));

// #3637: o que se falou na ligação, ou no áudio. Achado só ali (e não no texto), o trecho vem dele.
const falado = computed(
  () => props.mensagem.texto_da_ligacao || props.mensagem.transcribed_text
);
const peloFalado = computed(
  () =>
    Boolean(falado.value) &&
    !trechoComDestaque(textoNaTela.value, props.busca).some(
      parte => parte.destaque
    )
);
const pelaLigacao = computed(
  () => peloFalado.value && Boolean(props.mensagem.texto_da_ligacao)
);
const peloAudio = computed(() => peloFalado.value && !pelaLigacao.value);
const partes = computed(() =>
  trechoComDestaque(
    peloFalado.value ? falado.value : textoNaTela.value,
    props.busca
  )
);

const quem = computed(() => {
  const { message_type: tipo, sender_type: tipoDoRemetente } = props.mensagem;
  if (props.mensagem.private) return t('LISTA_DE_CONVERSAS.BUSCA.NOTA');
  if (tipo === ENTRADA) return '';
  if (tipoDoRemetente === 'User' && props.mensagem.sender_id === eu.value?.id) {
    return t('LISTA_DE_CONVERSAS.BUSCA.VOCE');
  }
  return primeiroNome(props.mensagem.sender_name || '');
});

const rotuloDeQuem = computed(() => {
  const separador = t('LISTA_DE_CONVERSAS.PREFIXO.SEPARADOR');
  if (pelaLigacao.value)
    return `${t('LISTA_DE_CONVERSAS.BUSCA.LIGACAO')}${separador}`;
  if (peloAudio.value)
    return `${t('LISTA_DE_CONVERSAS.BUSCA.AUDIO')}${separador}`;
  return quem.value ? `${quem.value}${separador}` : '';
});

// A busca mistura datas: "Hoje, 09:58", "Ontem, 16:10", "Terça, 11:05" na última semana; antes, a data inteira.
const SEMANA = 7;
const quando = computed(() => {
  const em = props.mensagem.created_at;
  const idioma = idiomaDoPainel(locale.value);
  const dia = rotuloDoDia({
    quando: em,
    agora: agora.value,
    fuso: fuso.value,
    t,
    idioma,
  });
  const dias = Math.round(
    (Date.parse(diaDaMensagem(agora.value, fuso.value)) -
      Date.parse(diaDaMensagem(em, fuso.value))) /
      86400000
  );
  if (dias >= SEMANA) return dia;
  return t('CONVERSA_CANAL.BUSCA.DIA_E_HORA', {
    dia: dia.charAt(0).toLocaleUpperCase(idioma) + dia.slice(1),
    hora: horaDaMensagem(em, fuso.value, idioma),
  });
});

// O leitor de tela lê só o rótulo: ele precisa dizer de quem é a mensagem, como o "Você:" que se vê.
const quemNoRotulo = computed(() => {
  if (props.mensagem.private) return t('CONVERSA_CANAL.BUSCA.QUEM_ARIA.NOTA');
  if (pelaLigacao.value) return t('CONVERSA_CANAL.BUSCA.QUEM_ARIA.LIGACAO');
  const minha = quem.value === t('LISTA_DE_CONVERSAS.BUSCA.VOCE');
  if (minha) {
    return t(
      peloAudio.value
        ? 'CONVERSA_CANAL.BUSCA.QUEM_ARIA.SEU_AUDIO'
        : 'CONVERSA_CANAL.BUSCA.QUEM_ARIA.SUA_MENSAGEM'
    );
  }
  const nome =
    quem.value ||
    primeiroNome(props.mensagem.sender_name || props.nomeDoContato);
  return t(
    peloAudio.value
      ? 'CONVERSA_CANAL.BUSCA.QUEM_ARIA.AUDIO'
      : 'CONVERSA_CANAL.BUSCA.QUEM_ARIA.MENSAGEM',
    { nome }
  );
});

const rotulo = computed(() =>
  t('CONVERSA_CANAL.BUSCA.RESULTADO_ARIA', {
    quem: quemNoRotulo.value,
    quando: quando.value,
    texto: partes.value.map(parte => parte.texto).join(''),
  })
);
</script>

<template>
  <button
    type="button"
    data-mensagem-achada-na-conversa
    class="flex flex-col w-full gap-1 px-6 py-3 min-h-11 text-start border-0 border-b border-n-weak hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-brand"
    :class="atual ? 'bg-n-alpha-2' : 'bg-transparent'"
    :aria-label="rotulo"
    :aria-current="atual ? 'true' : undefined"
    @click="emit('ir', mensagem.id)"
  >
    <span class="text-xs text-n-slate-11 tabular-nums">{{ quando }}</span>
    <span class="text-sm leading-5 text-n-slate-11 line-clamp-2 break-words">
      <span
        v-if="pelaLigacao"
        class="i-lucide-phone size-3.5 align-[-2px] me-1 text-n-slate-12"
        aria-hidden="true"
      />
      <span
        v-else-if="peloAudio"
        class="i-lucide-mic size-3.5 align-[-2px] me-1 text-n-slate-12"
        aria-hidden="true"
      />
      <span v-if="rotuloDeQuem" :class="QUEM">{{ rotuloDeQuem }}</span>
      <template v-for="(parte, indice) in partes" :key="indice">
        <mark v-if="parte.destaque" :class="MARCA">{{ parte.texto }}</mark>
        <span v-else>{{ parte.texto }}</span>
      </template>
    </span>
  </button>
</template>
