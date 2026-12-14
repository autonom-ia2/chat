<script setup>
// #3669 (telas 43 a 45) — o que o WhatsApp avisou sobre este número (linha na frente) e o mesmo número ligado em outro
// canal (aviso em cima, o único que pede ação: apagar o canal que sobrou).
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { fusoDaConta } from 'dashboard/helper/fusoDaConta';
import AvisoDaJornada from '../../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../../canais/conectar/BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../../../canais/conectar/PedirAjudaAEquipe.vue';
import {
  timelockEndFor,
  limitDate,
  limitDateTime,
} from '../../../settingsPage/whatsappHybridState';
import { useSoPodeVerOCanal, usePedidoAoAdmin } from './soPodeVerOCanal';

const props = defineProps({
  estado: { type: Object, required: true },
  agora: { type: Number, required: true },
  contaId: { type: [Number, String], required: true },
  // Este canal, para o pedido pronto de quem só vê (#3762).
  caixa: { type: Object, default: null },
  // 'topo': o aviso que pede ação (o mesmo número em outro canal), em cima. 'frente': o que o WhatsApp avisou sobre o
  // número vira uma linha de estado dentro da frente, porque não pede nada (diretor de arte, rodada 7).
  onde: { type: String, default: 'topo' },
});

const { t, locale } = useI18n();
// Quem só vê (#3791) não apaga canal: o aviso traz o pedido pronto, e o outro canal só para abrir e ler.
const soPodeVer = useSoPodeVerOCanal();
const pedido = usePedidoAoAdmin();
const { currentAccount } = useAccount();
const opcoesDeData = computed(() => ({
  locale: locale.value,
  timeZone: fusoDaConta(currentAccount.value),
  longo: true,
}));

const statusDoCiclo = computed(() => props.estado.capping?.status || 'NONE');
const perto = computed(() =>
  ['FIRST_WARNING', 'SECOND_WARNING'].includes(statusDoCiclo.value)
);

// Bloqueio do ciclo (até o fim do ciclo) ou limite temporário (até a hora informada). Os dois dizem a mesma coisa à pessoa.
const limite = computed(() => {
  if (statusDoCiclo.value === 'CAPPED') {
    const fim = props.estado.capping?.cycle_end;
    return { data: fim ? limitDate(fim, opcoesDeData.value) : '' };
  }
  const fim = timelockEndFor(props.estado, props.agora);
  if (!fim) return null;
  if (fim === true) return { data: '' };
  return {
    data: limitDateTime(props.estado.timelock.ends_at, opcoesDeData.value),
  };
});

// #3762: o servidor manda { id, nome } só dos canais que a pessoa abre. Quem muda cai direto no Apagar daquele canal (fim
// de Mais ajustes, já rolado e em destaque); quem só vê abre o canal para ler e pede para apagar pelo e-mail pronto.
const outrosCanais = computed(() => props.estado.same_number_inboxes || []);
const variosOutros = computed(() => outrosCanais.value.length > 1);
const tituloDoMesmoNumero = computed(() =>
  variosOutros.value
    ? t('CANAL_24H.AVISO.MESMO_NUMERO_TITULO_VARIOS', {
        n: outrosCanais.value.length,
      })
    : t('CANAL_24H.AVISO.MESMO_NUMERO_TITULO')
);
const textoDoMesmoNumero = computed(() => {
  if (soPodeVer.value)
    return variosOutros.value
      ? t('CANAL_24H.SO_VER.MESMO_NUMERO_VARIOS')
      : t('CANAL_24H.SO_VER.MESMO_NUMERO');
  return variosOutros.value
    ? t('CANAL_24H.AVISO.MESMO_NUMERO_TEXTO_VARIOS')
    : t('CANAL_24H.AVISO.MESMO_NUMERO_TEXTO');
});
const paraOCanal = id =>
  soPodeVer.value
    ? {
        name: 'settings_inbox_show',
        params: { accountId: props.contaId, inboxId: id },
      }
    : {
        name: 'settings_inbox_show',
        params: { accountId: props.contaId, inboxId: id, tab: 'mais-ajustes' },
        query: { apagar: '1' },
      };
// O e-mail ao administrador já diz qual canal apagar e por quê.
const pedidoParaApagar = computed(() => {
  if (!pedido.value?.email) return '';
  const outros = outrosCanais.value.map(({ nome }) => `“${nome}”`).join(', ');
  const assunto = t('CANAL_24H.SO_VER.APAGAR_ASSUNTO');
  const corpo = t('CANAL_24H.SO_VER.APAGAR_CORPO', {
    nome: pedido.value.nome,
    canal: props.caixa?.name || '',
    outros,
  });
  // O endereço também vai codificado: um # ou ? no e-mail cortaria o resto do pedido.
  const email = pedido.value.email;
  const arroba = email.lastIndexOf('@');
  const para = `${encodeURIComponent(email.slice(0, arroba))}@${encodeURIComponent(email.slice(arroba + 1))}`;
  return `mailto:${para}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(corpo)}`;
});
</script>

<template>
  <!-- O que pede ação vem primeiro; os avisos azuis só informam. -->
  <AvisoDaJornada
    v-if="onde === 'topo' && outrosCanais.length"
    data-aviso-mesmo-numero
    tom="ambar"
    icone="i-lucide-copy"
    :titulo="tituloDoMesmoNumero"
    :texto="textoDoMesmoNumero"
  >
    <template v-if="!soPodeVer" #acoes>
      <BotaoDaJornada
        v-for="canal in outrosCanais"
        :key="canal.id"
        data-abrir-outro-canal
        secundario
        seta
        :rotulo="t('CANAL_24H.AVISO.MESMO_NUMERO_ABRIR', { nome: canal.nome })"
        :para="paraOCanal(canal.id)"
      />
    </template>
    <template v-else #acoes>
      <BotaoDaJornada
        v-if="pedidoParaApagar"
        data-pedir-para-apagar
        secundario
        icone="i-lucide-mail"
        :rotulo="t('CANAL_24H.SO_VER.PEDIR_PARA_APAGAR', { nome: pedido.nome })"
        :href="pedidoParaApagar"
      />
      <PedirAjudaAEquipe
        v-else
        motivo="MESMO_NUMERO_SO_VER"
        prefixo="CANAL_24H.AJUDA"
        :caixa="caixa"
        oficial
      />
      <div class="flex flex-col sm:flex-row sm:flex-wrap sm:gap-x-4">
        <router-link
          v-for="canal in outrosCanais"
          :key="canal.id"
          data-abrir-outro-canal
          :to="paraOCanal(canal.id)"
          class="inline-flex items-center self-start gap-1 px-2 -mx-2 sm:mx-0 text-sm font-semibold rounded-lg min-h-11 text-n-blue-11 hover:underline underline-offset-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 [overflow-wrap:anywhere]"
        >
          {{ t('CANAL_24H.AVISO.MESMO_NUMERO_ABRIR', { nome: canal.nome }) }}
        </router-link>
      </div>
    </template>
  </AvisoDaJornada>
  <template v-if="onde === 'frente'">
    <p
      v-if="limite || perto"
      :data-aviso-limite="limite ? '' : undefined"
      :data-aviso-perto="limite ? undefined : ''"
      class="flex items-start gap-2 m-0 text-sm text-n-slate-12"
    >
      <span
        class="size-4 mt-0.5 shrink-0 text-n-blue-11"
        :class="limite ? 'i-lucide-hourglass' : 'i-lucide-gauge'"
        aria-hidden="true"
      />
      {{
        limite
          ? limite.data
            ? t('CANAL_24H.AVISO.LIMITE_LINHA', { data: limite.data })
            : t('CANAL_24H.AVISO.LIMITE_LINHA_SEM_DATA')
          : t('CANAL_24H.AVISO.PERTO_LINHA')
      }}
    </p>
  </template>
</template>
