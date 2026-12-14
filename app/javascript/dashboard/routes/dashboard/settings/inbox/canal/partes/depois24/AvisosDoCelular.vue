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
// #3886: cada canal traz a última conversa, para a pessoa saber qual apagar. O sem conversa vem primeiro, depois o
// parado há mais tempo; com dois ou mais, o primeiro é o sugerido, se for mesmo o menos usado (empate não sugere).
const DIA = 24 * 60 * 60 * 1000;
// Dias de calendário no fuso da conta: a conversa de ontem às 23h é "ontem" às 8h de hoje, não "hoje".
const diaDoCalendario = (instante, timeZone) =>
  Date.parse(
    new Intl.DateTimeFormat('en-CA', {
      timeZone,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    }).format(instante)
  );
const ultimaEm = canal =>
  canal.ultima_conversa_em ? Date.parse(canal.ultima_conversa_em) : null;
// Dias de calendário desde a última conversa, no fuso da conta; sem conversa, mais parado que qualquer outro.
const diasParado = canal => {
  const em = ultimaEm(canal);
  if (em === null) return Infinity;
  const fuso = opcoesDeData.value.timeZone;
  return Math.max(
    0,
    Math.round(
      (diaDoCalendario(props.agora, fuso) - diaDoCalendario(em, fuso)) / DIA
    )
  );
};
// Compara pelo que a pessoa lê ("hoje", "há 3 dias"): dois canais usados no mesmo dia empatam, e empate não sugere.
const menosUsadoPrimeiro = (a, b) => {
  const [da, db] = [diasParado(a), diasParado(b)];
  if (da === db) return 0;
  return da > db ? -1 : 1;
};
const outrosCanais = computed(() =>
  [...(props.estado.same_number_inboxes || [])].sort(menosUsadoPrimeiro)
);
const sugeridoId = computed(() => {
  const [primeiro, segundo] = outrosCanais.value;
  if (!segundo || menosUsadoPrimeiro(primeiro, segundo) === 0) return null;
  return primeiro.id;
});
const sinalDoCanal = canal => {
  const dias = diasParado(canal);
  if (dias === Infinity) return t('CANAL_24H.AVISO.MESMO_NUMERO_SEM_CONVERSA');
  const quando = new Intl.RelativeTimeFormat(locale.value.replace('_', '-'), {
    numeric: 'auto',
  }).format(-dias, 'day');
  return t('CANAL_24H.AVISO.MESMO_NUMERO_ULTIMA_CONVERSA', { quando });
};
// O canal a apagar (o sugerido, ou o único) diz antes do toque o que se perde (diretor de arte, #3886).
const candidatoAApagar = canal =>
  canal.id === sugeridoId.value || outrosCanais.value.length === 1;
// Quem só vê não apaga: a frase fala do que acontece se o canal for apagado por quem pode.
const oQueSePerde = canal => {
  if (!candidatoAApagar(canal)) return '';
  const semConversa = ultimaEm(canal) === null;
  if (soPodeVer.value)
    return semConversa
      ? t('CANAL_24H.SO_VER.MESMO_NUMERO_NADA_SE_PERDE')
      : t('CANAL_24H.SO_VER.MESMO_NUMERO_PERDE_CONVERSAS');
  return semConversa
    ? t('CANAL_24H.AVISO.MESMO_NUMERO_NADA_SE_PERDE')
    : t('CANAL_24H.AVISO.MESMO_NUMERO_PERDE_CONVERSAS');
};
// O nome quebra só depois de cada "_" (WhatsApp_LojaCentro_Unidade2), nunca no meio de uma palavra.
const partesDoNome = nome =>
  nome
    .split('_')
    .map((parte, ordem, partes) =>
      ordem < partes.length - 1 ? `${parte}_` : parte
    );
const idDoCanal = canal => `mesmo-numero-${canal.id}`;
const descricaoDoCanal = canal =>
  [
    canal.id === sugeridoId.value && `${idDoCanal(canal)}-sugerido`,
    `${idDoCanal(canal)}-sinal`,
    oQueSePerde(canal) && `${idDoCanal(canal)}-perde`,
  ]
    .filter(Boolean)
    .join(' ');
// Nenhum dos canais recebeu conversa: qualquer um pode sair, e o texto diz isso em vez de deixar a pessoa travada.
const nenhumComConversa = computed(
  () =>
    outrosCanais.value.length > 1 &&
    outrosCanais.value.every(canal => ultimaEm(canal) === null)
);
const variosOutros = computed(() => outrosCanais.value.length > 1);
const tituloDoMesmoNumero = computed(() =>
  variosOutros.value
    ? t('CANAL_24H.AVISO.MESMO_NUMERO_TITULO_VARIOS', {
        n: outrosCanais.value.length,
      })
    : t('CANAL_24H.AVISO.MESMO_NUMERO_TITULO')
);
const textoDoMesmoNumero = computed(() => {
  if (nenhumComConversa.value)
    return soPodeVer.value
      ? t('CANAL_24H.SO_VER.MESMO_NUMERO_NENHUM_COM_CONVERSA')
      : t('CANAL_24H.AVISO.MESMO_NUMERO_NENHUM_COM_CONVERSA');
  const [unico] = outrosCanais.value;
  if (unico && !variosOutros.value && ultimaEm(unico) === null)
    return soPodeVer.value
      ? t('CANAL_24H.SO_VER.MESMO_NUMERO_OUTRO_NUNCA')
      : t('CANAL_24H.AVISO.MESMO_NUMERO_OUTRO_NUNCA');
  if (sugeridoId.value !== null)
    return soPodeVer.value
      ? t('CANAL_24H.SO_VER.MESMO_NUMERO_COM_SUGESTAO')
      : t('CANAL_24H.AVISO.MESMO_NUMERO_COM_SUGESTAO');
  if (soPodeVer.value)
    return variosOutros.value
      ? t('CANAL_24H.SO_VER.MESMO_NUMERO_VARIOS')
      : t('CANAL_24H.SO_VER.MESMO_NUMERO');
  return variosOutros.value
    ? t('CANAL_24H.AVISO.MESMO_NUMERO_TEXTO_VARIOS')
    : t('CANAL_24H.AVISO.MESMO_NUMERO_TEXTO');
});
// O Apagar já rolado e em destaque só no canal a apagar (o sugerido, o único ou um sem conversa): o canal em uso abre
// em Mais ajustes sem o destaque vermelho, para ninguém apagar por engano o que usa hoje.
const paraOCanal = canal => {
  const params = { accountId: props.contaId, inboxId: canal.id };
  if (soPodeVer.value) return { name: 'settings_inbox_show', params };
  const destino = {
    name: 'settings_inbox_show',
    params: { ...params, tab: 'mais-ajustes' },
  };
  if (candidatoAApagar(canal) || diasParado(canal) === Infinity)
    destino.query = { apagar: '1' };
  return destino;
};
const emMinuscula = texto =>
  texto.charAt(0).toLocaleLowerCase() + texto.slice(1);
// O e-mail ao administrador já diz qual canal apagar e por quê.
const pedidoParaApagar = computed(() => {
  if (!pedido.value?.email) return '';
  const outros = outrosCanais.value.map(({ nome }) => `“${nome}”`).join(', ');
  const assunto = t('CANAL_24H.SO_VER.APAGAR_ASSUNTO');
  const sugerido = outrosCanais.value.find(({ id }) => id === sugeridoId.value);
  // O administrador recebe também qual canal parece sem uso, para não ter a mesma dúvida.
  const corpo = sugerido
    ? t('CANAL_24H.SO_VER.APAGAR_CORPO_SUGERIDO', {
        nome: pedido.value.nome,
        canal: props.caixa?.name || '',
        outros,
        sugerido: sugerido.nome,
        sinal: emMinuscula(sinalDoCanal(sugerido)),
      })
    : t('CANAL_24H.SO_VER.APAGAR_CORPO', {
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
    <ul class="flex flex-col gap-2 p-0 m-0 list-none">
      <li
        v-for="canal in outrosCanais"
        :key="canal.id"
        data-outro-canal
        class="flex flex-col"
      >
        <router-link
          data-abrir-outro-canal
          :to="paraOCanal(canal)"
          :aria-label="
            t('CANAL_24H.AVISO.MESMO_NUMERO_ABRIR', { nome: canal.nome })
          "
          :aria-describedby="descricaoDoCanal(canal)"
          class="flex items-center gap-3 px-4 py-3 transition rounded-xl min-h-14 bg-n-solid-1 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
          :class="
            canal.id === sugeridoId
              ? 'ring-2 ring-inset ring-n-amber-8'
              : 'ring-1 ring-inset ring-n-strong'
          "
        >
          <span
            class="i-ri-whatsapp-line size-5 shrink-0 text-n-slate-11"
            aria-hidden="true"
          />
          <div class="flex flex-col flex-1 min-w-0 gap-1">
            <!-- Cada parte é um bloco: a linha só quebra entre elas, e uma parte maior que a linha ainda quebra dentro. -->
            <div class="text-base font-semibold text-n-slate-12 break-words">
              <div
                v-for="(parte, ordem) in partesDoNome(canal.nome)"
                :key="ordem"
                class="inline-block max-w-full"
              >
                {{ parte }}
              </div>
            </div>
            <span class="flex flex-wrap items-center gap-x-2 gap-y-1">
              <span
                v-if="canal.id === sugeridoId"
                :id="`${idDoCanal(canal)}-sugerido`"
                data-sugerido-para-apagar
                class="inline-flex items-center gap-1 px-2 py-0.5 text-xs font-semibold rounded-full bg-n-amber-4 text-n-amber-12"
              >
                <span
                  v-if="!soPodeVer"
                  class="i-lucide-trash-2 size-3.5 shrink-0"
                  aria-hidden="true"
                />
                {{
                  soPodeVer
                    ? t('CANAL_24H.SO_VER.MESMO_NUMERO_PARECE_SEM_USO')
                    : t('CANAL_24H.AVISO.MESMO_NUMERO_SUGERIDO')
                }}
              </span>
              <span
                :id="`${idDoCanal(canal)}-sinal`"
                data-sinal-do-canal
                class="text-sm text-n-slate-11"
              >
                {{ sinalDoCanal(canal) }}
              </span>
            </span>
            <span
              v-if="oQueSePerde(canal)"
              :id="`${idDoCanal(canal)}-perde`"
              data-o-que-se-perde
              class="flex items-start gap-1.5 text-sm text-n-slate-12"
            >
              <span
                class="i-lucide-info size-4 mt-0.5 shrink-0 text-n-slate-11"
                aria-hidden="true"
              />
              {{ oQueSePerde(canal) }}
            </span>
          </div>
          <span
            class="i-lucide-arrow-right size-5 shrink-0 text-n-slate-11 rtl:rotate-180"
            aria-hidden="true"
          />
        </router-link>
      </li>
    </ul>
    <template v-if="soPodeVer" #acoes>
      <BotaoDaJornada
        v-if="pedidoParaApagar"
        data-pedir-para-apagar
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
        principal
      />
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
