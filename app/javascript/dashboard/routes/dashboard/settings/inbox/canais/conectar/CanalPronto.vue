<script setup>
// #3651 — Pronto: o que ficou ligado (o canal, o número e quem atende) e um botão principal só, "Ver as conversas". O
// resto é opcional e fica embaixo. Quem terminou sem ler o QR Code vê outra tela: a última etapa não ganha o ✓, o título
// diz o que falta e o botão principal leva de volta ao QR Code.
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import { idiomaDoPainel } from 'dashboard/components-next/conversa-canal/dataDaConversa';
import NumeroComBandeira from '../NumeroComBandeira.vue';
import { enderecoDoCanal } from '../estadoDoCanal';
import { conexaoDoCanal } from './conexaoDoCanal';
import { useCanalDaJornada } from './useCanalDaJornada';
import MolduraDaJornada from './MolduraDaJornada.vue';
import AvisoDaJornada from './AvisoDaJornada.vue';
import BotaoDaJornada from './BotaoDaJornada.vue';
import SemCanal from './SemCanal.vue';
import { ROTAS, rotaDoPasso } from './jornada';

const { t, locale } = useI18n();
const route = useRoute();
const {
  accountId,
  inboxId,
  caixa,
  buscando,
  falhou,
  buscarCanais,
  listaDeCanais,
} = useCanalDaJornada();

// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = (chave, valores) =>
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.${chave}`, valores);

const eu = useMapGetter('getCurrentUser');
const conexao = computed(() => conexaoDoCanal(caixa.value));
const conectado = computed(() => conexao.value === 'conectado');
// Número bloqueado ou conserto do nosso lado: ler o QR Code não resolve, e a tela não manda ler. O botão abre a conexão
// do canal, que explica o que falta.
const parada = computed(() => conexao.value === 'parada');
const tituloDoQueFalta = computed(() =>
  parada.value ? tk('PARADA.TITULO') : tk('FALTA.TITULO')
);
const numero = computed(() => enderecoDoCanal(caixa.value));

// Quem atende, como se fala: "Você e Bruno Lima". Se a busca falhar, a linha some: o resto do resumo continua certo.
const nomes = ref(null);
onMounted(async () => {
  try {
    const { data } = await InboxMembersAPI.show(inboxId.value);
    const pessoas = data.payload || [];
    nomes.value = [
      ...(pessoas.some(pessoa => pessoa.id === eu.value.id)
        ? [tk('RESUMO.VOCE')]
        : []),
      ...pessoas
        .filter(pessoa => pessoa.id !== eu.value.id)
        .map(pessoa => pessoa.name),
    ];
  } catch {
    nomes.value = null;
  }
});
const quemAtende = computed(() => {
  if (!nomes.value) return '';
  if (!nomes.value.length) return tk('RESUMO.NINGUEM');
  return new Intl.ListFormat(idiomaDoPainel(locale.value), {
    style: 'long',
    type: 'conjunction',
  }).format(nomes.value);
});

const verConversas = computed(() => ({
  name: 'inbox_dashboard',
  params: { accountId: accountId.value, inbox_id: inboxId.value },
}));
const configuracoes = aba => ({
  name: 'settings_inbox_show',
  params: {
    accountId: accountId.value,
    inboxId: inboxId.value,
    ...(aba ? { tab: aba } : {}),
  },
});
const proximos = computed(() => [
  { chave: 'TESTE', icone: 'i-lucide-send', destino: verConversas.value },
  {
    chave: 'ANTIGAS',
    icone: 'i-lucide-history',
    destino: configuracoes('connection'),
  },
  {
    chave: 'AJUSTAR',
    icone: 'i-lucide-sliders-horizontal',
    destino: configuracoes(),
  },
]);
</script>

<template>
  <SemCanal
    v-if="!caixa"
    :passo="3"
    :titulo="tk('TITULO')"
    :buscando="buscando"
    :falhou="falhou"
    :lista-de-canais="listaDeCanais"
    @tentar="buscarCanais"
  />
  <MolduraDaJornada
    v-else
    :passo="conectado ? 4 : 3"
    :titulo="conectado ? tk('TITULO') : tituloDoQueFalta"
  >
    <template #apoio>
      <p>{{ conectado ? tk('APOIO') : tk('FALTA.APOIO') }}</p>
    </template>

    <section
      data-canal-pronto
      :data-conectado="conectado"
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <AvisoDaJornada
        v-if="!conectado"
        :data-falta-o-qr="!parada || undefined"
        :data-conexao-parada="parada || undefined"
        alerta
        :icone="parada ? 'i-lucide-unplug' : 'i-lucide-qr-code'"
        :titulo="parada ? tk('PARADA.AVISO_TITULO') : tk('FALTA.AVISO_TITULO')"
        :texto="
          parada
            ? tk('PARADA.AVISO_TEXTO', { nome: caixa.name })
            : tk('FALTA.AVISO_TEXTO', { nome: caixa.name })
        "
      />

      <dl
        data-resumo
        class="grid grid-cols-1 gap-3 p-0 m-0"
        :class="quemAtende ? 'sm:grid-cols-3' : 'sm:grid-cols-2'"
      >
        <div class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1">
          <dt class="text-sm text-n-slate-11">{{ tk('RESUMO.CANAL') }}</dt>
          <dd class="m-0 text-lg font-semibold break-words text-n-slate-12">
            {{ caixa.name }}
          </dd>
        </div>
        <div class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1">
          <dt class="text-sm text-n-slate-11">{{ tk('RESUMO.NUMERO') }}</dt>
          <dd class="m-0 text-lg font-semibold text-n-slate-12">
            <NumeroComBandeira :texto="numero" />
          </dd>
        </div>
        <div
          v-if="quemAtende"
          class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1"
          data-quem
        >
          <dt class="text-sm text-n-slate-11">{{ tk('RESUMO.QUEM') }}</dt>
          <dd class="m-0 text-lg font-semibold break-words text-n-slate-12">
            {{ quemAtende }}
          </dd>
        </div>
      </dl>

      <div class="flex flex-col gap-3 sm:flex-row">
        <template v-if="conectado">
          <BotaoDaJornada
            data-ver-conversas
            seta
            :para="verConversas"
            :rotulo="tk('VER_CONVERSAS')"
          />
          <BotaoDaJornada
            data-outro-canal
            secundario
            icone="i-lucide-plus"
            :para="{ name: 'settings_inbox_new', params: { accountId } }"
            :rotulo="tk('OUTRO_CANAL')"
          />
        </template>
        <template v-else>
          <BotaoDaJornada
            data-ler-agora
            :icone="parada ? '' : 'i-lucide-qr-code'"
            :seta="parada"
            :para="rotaDoPasso(route, ROTAS.CONECTAR)"
            :rotulo="parada ? tk('PARADA.VER') : tk('FALTA.LER_AGORA')"
          />
          <BotaoDaJornada
            data-ir-para-canais
            secundario
            :para="listaDeCanais"
            :rotulo="tk('FALTA.IR_CANAIS')"
          />
        </template>
      </div>
    </section>

    <section
      v-if="conectado"
      data-proximos
      aria-labelledby="canal-pronto-proximos"
      class="flex flex-col gap-4"
    >
      <h2
        id="canal-pronto-proximos"
        class="m-0 text-xl font-semibold tracking-tight text-n-slate-12"
      >
        {{ tk('SE_QUISER') }}
      </h2>
      <ul class="grid grid-cols-1 gap-3 p-0 m-0 list-none md:grid-cols-3">
        <li v-for="item in proximos" :key="item.chave">
          <router-link
            :to="item.destino"
            :data-proximo="item.chave"
            class="flex items-start h-full gap-3 p-4 transition shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak hover:ring-n-slate-7 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
          >
            <span
              class="grid shrink-0 place-items-center rounded-xl size-10 bg-n-alpha-2 text-n-slate-11"
              aria-hidden="true"
            >
              <span class="size-5" :class="item.icone" />
            </span>
            <span class="flex flex-col flex-1 min-w-0 gap-0.5">
              <span class="text-base font-semibold text-n-slate-12">
                {{ tk(`PROXIMOS.${item.chave}.TITULO`) }}
              </span>
              <span class="text-sm leading-relaxed text-n-slate-11">
                {{ tk(`PROXIMOS.${item.chave}.TEXTO`, { numero }) }}
              </span>
            </span>
            <span
              class="i-lucide-arrow-right size-5 shrink-0 mt-0.5 text-n-slate-10 rtl:rotate-180"
              aria-hidden="true"
            />
          </router-link>
        </li>
      </ul>
    </section>
  </MolduraDaJornada>
</template>
