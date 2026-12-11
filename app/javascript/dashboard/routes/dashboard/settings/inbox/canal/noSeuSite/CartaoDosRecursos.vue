<script setup>
// #3669 — "O que o cliente pode fazer no chat": cada chave salva na hora, com "Salvo · Desfazer". As chaves de recurso do
// chat moram numa lista só no servidor (selected_feature_flags), junto de "Abrir dentro de aplicativo", que é de Mais
// ajustes: este cartão manda a lista inteira, trocando só as quatro dele e mantendo as outras como estão no servidor.
import { computed, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import LinhaComChave from './LinhaComChave.vue';
import SalvoDesfazer from './SalvoDesfazer.vue';
import { useSalvarNoCanal } from './useSalvarNoCanal';

const props = defineProps({
  inbox: { type: Object, required: true },
  travada: { type: Boolean, default: false },
  // "Continuar por e-mail" só existe com o e-mail de entrada ligado na conta; no Chatwoot Cloud sem ele, aparece travada
  // com o motivo (mesma regra da tela de sempre).
  continuidade: { type: String, default: 'escondida' }, // 'livre' | 'travada' | 'escondida'
});

const RECURSOS = [
  'attachments',
  'emoji_picker',
  'end_conversation',
  'use_inbox_avatar_for_bot',
];

const { t } = useI18n();
const id = useId();
const salvamento = useSalvarNoCanal(() => props.inbox.id);

const lerDoCanal = () => ({
  flags: [...(props.inbox.selected_feature_flags || [])],
  pedirEmail: Boolean(props.inbox.enable_email_collect),
  depoisDeEncerrada: Boolean(props.inbox.allow_messages_after_resolved),
  porEmail: Boolean(props.inbox.continuity_via_email),
});
const valores = ref(lerDoCanal());
watch(
  () => [
    props.inbox.selected_feature_flags,
    props.inbox.enable_email_collect,
    props.inbox.allow_messages_after_resolved,
    props.inbox.continuity_via_email,
  ],
  () => {
    if (salvamento.estado.value === 'erro') return;
    valores.value = lerDoCanal();
  }
);

const listaDeRecursos = (base, recurso, ligado) => {
  const sem = base.filter(chave => chave !== recurso);
  return ligado ? [...sem, recurso] : sem;
};

// O que cada linha manda ao servidor, ligada ou desligada.
const camposDe = (chave, ligado) => {
  if (RECURSOS.includes(chave)) {
    // Parte da lista que está no servidor agora: a chave de outra parte (app) não volta ao valor velho.
    const doServidor = props.inbox.selected_feature_flags || [];
    const minhas = RECURSOS.filter(recurso =>
      recurso === chave ? ligado : valores.value.flags.includes(recurso)
    );
    return {
      channel: {
        selected_feature_flags: [
          ...doServidor.filter(flag => !RECURSOS.includes(flag)),
          ...minhas,
        ],
      },
    };
  }
  if (chave === 'pedirEmail') return { enable_email_collect: ligado };
  if (chave === 'depoisDeEncerrada')
    return { allow_messages_after_resolved: ligado };
  return { channel: { continuity_via_email: ligado } };
};

// O que está salvo no canal agora: é para onde o Desfazer volta (e não para uma escolha da tela que não salvou).
const noServidor = chave => {
  if (RECURSOS.includes(chave))
    return {
      channel: {
        selected_feature_flags: [...(props.inbox.selected_feature_flags || [])],
      },
    };
  if (chave === 'pedirEmail')
    return { enable_email_collect: Boolean(props.inbox.enable_email_collect) };
  if (chave === 'depoisDeEncerrada')
    return {
      allow_messages_after_resolved: Boolean(
        props.inbox.allow_messages_after_resolved
      ),
    };
  return {
    channel: {
      continuity_via_email: Boolean(props.inbox.continuity_via_email),
    },
  };
};

const ligada = chave =>
  RECURSOS.includes(chave)
    ? valores.value.flags.includes(chave)
    : valores.value[chave];

// A linha tocada por último: o "Salvando…", o "Salvo · Desfazer" e o erro aparecem nela, perto do dedo.
const ultimaChave = ref('');
const mudar = (chave, ligado) => {
  if (props.travada) return;
  ultimaChave.value = chave;
  const antes = noServidor(chave);
  const campos = camposDe(chave, ligado);
  if (RECURSOS.includes(chave))
    valores.value.flags = listaDeRecursos(valores.value.flags, chave, ligado);
  else valores.value[chave] = ligado;
  salvamento.salvar(campos, antes);
};

const linhas = computed(() => {
  const texto = chave =>
    t(`CANAIS_DE_ATENDIMENTO.CANAL.SITE.RECURSOS.${chave}`);
  const lista = [
    {
      chave: 'attachments',
      titulo: texto('ARQUIVOS'),
      apoio: texto('ARQUIVOS_APOIO'),
    },
    { chave: 'emoji_picker', titulo: texto('EMOJIS') },
    {
      chave: 'end_conversation',
      titulo: texto('ENCERRAR'),
      apoio: texto('ENCERRAR_APOIO'),
    },
    {
      chave: 'depoisDeEncerrada',
      titulo: texto('DEPOIS'),
      apoio: texto('DEPOIS_APOIO'),
    },
    {
      chave: 'pedirEmail',
      titulo: texto('PEDIR_EMAIL'),
      apoio: texto('PEDIR_EMAIL_APOIO'),
    },
  ];
  if (props.continuidade !== 'escondida')
    lista.push({
      chave: 'porEmail',
      titulo: texto('POR_EMAIL'),
      apoio:
        props.continuidade === 'travada'
          ? texto('POR_EMAIL_TRAVADA')
          : texto('POR_EMAIL_APOIO'),
      travada: props.continuidade === 'travada',
    });
  lista.push({
    chave: 'use_inbox_avatar_for_bot',
    titulo: texto('FOTO_NO_ROBO'),
    apoio: texto('FOTO_NO_ROBO_APOIO'),
  });
  return lista;
});
</script>

<template>
  <section
    class="flex flex-col gap-2 p-5 shadow-sm sm:p-6 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    data-cartao="recursos"
    :aria-labelledby="`${id}-titulo`"
  >
    <h3
      :id="`${id}-titulo`"
      class="m-0 mb-1 text-lg font-semibold text-n-slate-12"
    >
      {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.RECURSOS.TITULO') }}
    </h3>
    <ul class="p-0 m-0 list-none divide-y divide-n-weak">
      <li
        v-for="linha in linhas"
        :key="linha.chave"
        :data-recurso="linha.chave"
      >
        <LinhaComChave
          :model-value="ligada(linha.chave)"
          :titulo="linha.titulo"
          :apoio="linha.apoio"
          :travada="travada || linha.travada"
          @update:model-value="mudar(linha.chave, $event)"
        />
        <SalvoDesfazer
          v-if="
            !travada && salvamento.estado.value && ultimaChave === linha.chave
          "
          class="pb-3"
          :estado="salvamento.estado.value"
          :pode-desfazer="salvamento.podeDesfazer()"
          :o-que="linha.titulo"
          :falhas="salvamento.falhas.value"
          :inbox="inbox"
          @desfazer="salvamento.desfazer"
          @tentar-de-novo="salvamento.tentarDeNovo"
        />
      </li>
    </ul>
  </section>
</template>
