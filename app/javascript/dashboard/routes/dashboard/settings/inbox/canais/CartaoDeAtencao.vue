<script setup>
// #3614 — um cartão por canal com problema no "Precisa da sua atenção": o que aconteceu, o que isso muda para a pessoa e
// um passo só para resolver. Em conserto é nosso: âmbar e sem botão. Sem permissão: a quem pedir.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import Button from 'dashboard/components-next/button/Button.vue';
import IconeDoCanal from './IconeDoCanal.vue';
import { ESTADOS, plataformaDoLogin } from './estadoDoCanal';
import { normalizar } from 'dashboard/helper/normalizarTexto';
import { haQuantoTempo } from './haQuantoTempo';

const props = defineProps({
  caixa: { type: Object, required: true },
  estado: { type: String, required: true },
  nome: { type: String, required: true },
  // Reconectar o WhatsApp do celular: quem gerencia os canais (administrador ou inbox_manage).
  podeConectar: { type: Boolean, default: false },
  // Entrar de novo na conta do Instagram, Facebook, e-mail: quem gerencia integrações (integration_manage).
  podeEntrar: { type: Boolean, default: false },
  agora: { type: Number, required: true },
});

const { t, locale } = useI18n();
const router = useRouter();

const chaveDaPlataforma = computed(() => plataformaDoLogin(props.caixa));
const plataforma = computed(() =>
  chaveDaPlataforma.value === 'CONTA'
    ? ''
    : t(`CANAIS_DE_ATENDIMENTO.PLATAFORMA.${chaveDaPlataforma.value}`)
);

// "WhatsApp Vendas" já diz que é WhatsApp: não vira "O WhatsApp WhatsApp Vendas".
const canal = computed(() =>
  normalizar(props.nome).startsWith('whatsapp')
    ? props.nome
    : t('CANAIS_DE_ATENDIMENTO.ATENCAO.WHATSAPP_DE', { nome: props.nome })
);

const quando = computed(() =>
  haQuantoTempo(props.caixa.waha_desconectada_desde, {
    locale: locale?.value,
    agora: props.agora,
  })
);

const texto = computed(() => {
  const nome = props.nome;
  const params = { nome, canal: canal.value, quando: quando.value };
  switch (props.estado) {
    case ESTADOS.CAIU:
      return quando.value
        ? t('CANAIS_DE_ATENDIMENTO.ATENCAO.CAIU', params)
        : t('CANAIS_DE_ATENDIMENTO.ATENCAO.CAIU_SEM_QUANDO', params);
    case ESTADOS.NUNCA_CONECTOU:
      return t('CANAIS_DE_ATENDIMENTO.ATENCAO.NUNCA_CONECTOU', params);
    case ESTADOS.BLOQUEADO:
      return t('CANAIS_DE_ATENDIMENTO.ATENCAO.BLOQUEADO', params);
    case ESTADOS.EM_CONSERTO:
      return quando.value
        ? t('CANAIS_DE_ATENDIMENTO.ATENCAO.EM_CONSERTO_DESDE', params)
        : t('CANAIS_DE_ATENDIMENTO.ATENCAO.EM_CONSERTO', params);
    default:
      return plataforma.value
        ? t('CANAIS_DE_ATENDIMENTO.ATENCAO.PEDE_LOGIN', {
            nome,
            plataforma: plataforma.value,
          })
        : t('CANAIS_DE_ATENDIMENTO.ATENCAO.PEDE_LOGIN_CONTA', { nome });
  }
});

// A aba Conexão já mostra o QR (caiu, nunca conectou) e o que fazer com o número bloqueado (BloqueioDoWhatsapp), como a
// FaixaDoWhatsapp. O pedido de login mostra o "Entrar de novo" (Reauthorize) no topo da tela do canal.
const ACOES = {
  [ESTADOS.CAIU]: { chave: 'CONECTAR_DE_NOVO', aba: 'connection' },
  [ESTADOS.NUNCA_CONECTOU]: { chave: 'CONECTAR', aba: 'connection' },
  [ESTADOS.BLOQUEADO]: { chave: 'VER_O_QUE_FAZER', aba: 'connection' },
  [ESTADOS.PEDE_LOGIN]: { chave: 'ENTRAR' },
};
const acao = computed(() => ACOES[props.estado] || null);

const temPermissao = computed(() =>
  props.estado === ESTADOS.PEDE_LOGIN ? props.podeEntrar : props.podeConectar
);

const rotuloDaAcao = computed(() => {
  if (acao.value.chave === 'ENTRAR' && !plataforma.value)
    return t('CANAIS_DE_ATENDIMENTO.ATENCAO.ENTRAR_DE_NOVO');
  return t(`CANAIS_DE_ATENDIMENTO.ATENCAO.${acao.value.chave}`, {
    plataforma: plataforma.value,
  });
});

const emConserto = computed(() => props.estado === ESTADOS.EM_CONSERTO);

const ICONES = {
  [ESTADOS.CAIU]: 'i-lucide-wifi-off',
  [ESTADOS.NUNCA_CONECTOU]: 'i-lucide-qr-code',
  [ESTADOS.BLOQUEADO]: 'i-lucide-ban',
  [ESTADOS.EM_CONSERTO]: 'i-lucide-wrench',
  [ESTADOS.PEDE_LOGIN]: 'i-lucide-log-in',
};

const resolver = () =>
  router.push({
    name: 'settings_inbox_show',
    params: {
      inboxId: props.caixa.id,
      ...(acao.value.aba ? { tab: acao.value.aba } : {}),
    },
  });
</script>

<template>
  <li
    class="flex flex-col gap-4 p-4 border rounded-2xl sm:flex-row sm:items-center"
    :class="
      emConserto
        ? 'border-n-amber-5 bg-n-amber-2'
        : 'border-n-ruby-5 bg-n-ruby-2'
    "
    :data-atencao="estado"
  >
    <div class="flex items-center flex-1 min-w-0 gap-3">
      <span class="relative shrink-0">
        <IconeDoCanal :caixa="caixa" />
        <span
          class="absolute grid rounded-full -bottom-1 -end-1 size-6 place-items-center ring-2"
          :class="
            emConserto
              ? 'bg-n-amber-9 text-white ring-n-amber-2'
              : 'bg-n-ruby-9 text-white ring-n-ruby-2'
          "
          aria-hidden="true"
        >
          <span class="size-3.5" :class="ICONES[estado]" />
        </span>
      </span>
      <div class="flex flex-col min-w-0 gap-1">
        <p class="mb-0 text-sm font-medium break-words text-n-slate-12">
          {{ texto }}
        </p>
        <p
          v-if="acao && !temPermissao"
          data-sem-permissao
          class="mb-0 text-sm text-n-slate-11"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.ATENCAO.SEM_PERMISSAO') }}
        </p>
      </div>
    </div>
    <Button
      v-if="acao && temPermissao"
      data-resolver
      :label="rotuloDaAcao"
      :aria-label="
        $t('CANAIS_DE_ATENDIMENTO.ATENCAO.ROTULO_DA_ACAO', {
          acao: rotuloDaAcao,
          nome,
        })
      "
      :color="estado === ESTADOS.BLOQUEADO ? 'slate' : 'blue'"
      class="self-stretch min-h-11 sm:self-center sm:min-w-44 shrink-0"
      @click="resolver"
    />
  </li>
</template>
