<script setup>
// #3911 — Conectar o Instagram: um botão principal, os três passos do que vai acontecer e o aviso do perfil
// profissional. O login é o de sempre (o do Instagram, página inteira): o toque pede o endereço ao servidor e a página vai
// para lá. A volta com erro cai de novo aqui, com o motivo no endereço, e cada caso tem frase e saída: saiu antes de
// permitir, o Instagram não confirmou, limite do plano e conectar pausado. O pedido do endereço que falha (internet, a
// Meta fora) também fica na tela, no lugar da notificação que sumia. A volta sem erro vai para Quem atende.
import {
  computed,
  nextTick,
  onMounted,
  ref,
  useId,
  watch,
  onUnmounted,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import instagramClient from 'dashboard/api/channel/instagramClient';
import MolduraDaJornada from '../MolduraDaJornada.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../PedirAjudaAEquipe.vue';
import ComoMudarProfissional from './ComoMudarProfissional.vue';
import {
  estadoDaVolta,
  estadoDoPedido,
  perfilDoInstagram,
  tirarDoEndereco,
} from './metaDaJornada';

const props = defineProps({
  // A conta não tem o Instagram liberado, ou a instalação pausou canais novos da Meta: o botão não aparece.
  foraDoAr: { type: Boolean, default: false },
});

const { t } = useI18n();
const route = useRoute();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const ti = (chave, valores) => t(`CONECTAR_META.INSTAGRAM.${chave}`, valores);
const AJUDA = 'CONECTAR_META.INSTAGRAM.AJUDA';

// 'inicio' | 'abrindo' | 'nao-abriu' | 'saiu' | 'nao-confirmou' | 'limite' | 'fora'
const estado = ref('inicio');
const liberaAberto = ref(false);
const outrosAberto = ref(false);
const idLibera = useId();
const idOutros = useId();

const papel = useMapGetter('getCurrentRole');
const admin = computed(() => papel.value === 'administrator');
const listaDeCanais = computed(() => ({
  name: 'settings_inbox_list',
  params: { accountId: route.params.accountId },
}));
const plano = computed(() => ({
  name: 'billing_settings_index',
  params: { accountId: route.params.accountId },
}));

// Os Instagram que a conta já tem: entrar de novo com o mesmo perfil só renova a ligação (o servidor reaproveita o canal),
// e a tela diz isso antes, com o atalho para o canal.
const getInboxes = useMapGetter('inboxes/getInboxes');
const jaConectados = computed(() =>
  (getInboxes.value || []).filter(
    caixa => caixa.channel_type === INBOX_TYPES.INSTAGRAM
  )
);
const perfisJaConectados = computed(() =>
  jaConectados.value.map(perfilDoInstagram).join(', ')
);
const canalJaConectado = computed(() => ({
  name: 'settings_inbox_show',
  params: {
    accountId: route.params.accountId,
    inboxId: jaConectados.value[0]?.id,
  },
}));

// A Meta às vezes demora a responder: o pedido do endereço tenta mais duas vezes sozinho, com uma frase de que está
// tentando, antes de mostrar "não abriu". O `forbidden` (canal não liberado) não melhora tentando de novo.
const ESPERAS = [1500, 3000];
const tentandoDeNovo = ref(false);
const esperar = ms =>
  new Promise(resolve => {
    setTimeout(resolve, ms);
  });
// Quem sai da tela no meio das tentativas não é levado ao Instagram depois.
let ativo = true;
onUnmounted(() => {
  ativo = false;
});
const pedirEndereco = async (tentativa = 0) => {
  try {
    const { data } = await instagramClient.generateAuthorization();
    if (!data?.url) throw new Error('sem endereço');
    return data.url;
  } catch (erro) {
    const final = estadoDoPedido(erro);
    if (final === 'fora' || tentativa >= ESPERAS.length) throw erro;
    tentandoDeNovo.value = true;
    await esperar(ESPERAS[tentativa]);
    if (!ativo) throw erro;
    return pedirEndereco(tentativa + 1);
  }
};
const conectar = async () => {
  if (estado.value === 'abrindo') return;
  estado.value = 'abrindo';
  tentandoDeNovo.value = false;
  try {
    const endereco = await pedirEndereco();
    if (ativo) window.location.href = endereco;
  } catch (erro) {
    estado.value = estadoDoPedido(erro);
  }
};

onMounted(() => {
  // Lido do endereço de verdade, e não do roteador: depois de limpo, outra montagem da tela (a página guarda as telas
  // abertas) não vê o sinal de novo nem abre o Instagram duas vezes.
  const sinais = new URL(window.location.href).searchParams;
  const errorType = sinais.get('error_type');
  const code = sinais.get('code');
  const deNovo = sinais.get('de_novo');
  const daVolta = estadoDaVolta({ errorType, code });
  if (daVolta) estado.value = daVolta;
  // O motivo sai do endereço: no F5 a tela volta ao começo, e não ao erro de antes.
  if (errorType || code || sinais.get('error_message') || deNovo)
    tirarDoEndereco(['error_type', 'code', 'error_message', 'de_novo']);
  // "Não é este perfil?" desfez o canal e veio entrar de novo: a página vai direto para o Instagram.
  if (deNovo === '1' && !daVolta && !props.foraDoAr) conectar();
});

const quadro = ref(null);
watch(estado, async () => {
  await nextTick();
  // O foco vai ao título do aviso: o leitor de tela lê o que aconteceu, e nenhum botão fica destacado sem teclado.
  quadro.value?.querySelector('[data-aviso] [data-aviso-titulo]')?.focus();
});

const naoConecta = computed(() => props.foraDoAr || estado.value === 'fora');
const noComeco = computed(() => ['inicio', 'abrindo'].includes(estado.value));
const APOIO = {
  'nao-abriu': 'NAO_ABRIU.APOIO',
  saiu: 'SAIU.APOIO',
  'nao-confirmou': 'NAO_CONFIRMOU.APOIO',
  limite: 'LIMITE.APOIO',
};
const apoio = computed(() => {
  if (naoConecta.value) return ti('FORA.APOIO');
  return ti(APOIO[estado.value] || 'INICIO.APOIO');
});
</script>

<template>
  <MolduraDaJornada
    :passo="1"
    canal="instagram"
    :titulo="ti('TITULO')"
    volta-para-a-escolha
  >
    <template #apoio>
      <p>{{ apoio }}</p>
    </template>

    <section
      ref="quadro"
      data-conectar-instagram
      :data-estado="naoConecta ? 'fora' : estado"
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <AvisoDaJornada
        v-if="naoConecta"
        data-fora
        alerta
        :titulo="ti('FORA.TITULO')"
        :texto="ti('FORA.TEXTO')"
      >
        <template #acoes>
          <PedirAjudaAEquipe :prefixo="AJUDA" motivo="FORA" principal />
          <BotaoDaJornada
            data-voltar-aos-canais
            secundario
            :para="listaDeCanais"
            :rotulo="ti('FORA.VOLTAR')"
          />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'nao-abriu'"
        data-nao-abriu
        alerta
        :titulo="ti('NAO_ABRIU.TITULO')"
        :texto="ti('NAO_ABRIU.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-tentar-de-novo
            icone="i-ri-instagram-line"
            :rotulo="ti('NAO_ABRIU.BOTAO')"
            @click="conectar"
          />
          <PedirAjudaAEquipe :prefixo="AJUDA" motivo="NAO_ABRIU" discreto />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'saiu'"
        data-saiu
        alerta
        :titulo="ti('SAIU.TITULO')"
        :texto="ti('SAIU.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-entrar-de-novo
            icone="i-ri-instagram-line"
            :rotulo="ti('SAIU.BOTAO')"
            @click="conectar"
          />
          <PedirAjudaAEquipe :prefixo="AJUDA" motivo="SAIU" discreto />
        </template>
        <template #rodape>
          <button
            type="button"
            data-outros-casos
            :aria-expanded="outrosAberto"
            :aria-controls="idOutros"
            class="inline-flex items-center self-start gap-1.5 px-1 -ms-1 text-base font-semibold text-start rounded-lg min-h-11 text-n-slate-12 hover:text-n-blue-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="outrosAberto = !outrosAberto"
          >
            {{ ti('SAIU.OUTROS') }}
            <span
              class="size-5"
              :class="
                outrosAberto ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
              "
              aria-hidden="true"
            />
          </button>
          <ul
            v-if="outrosAberto"
            :id="idOutros"
            class="flex flex-col gap-2 p-0 m-0 text-base leading-relaxed list-disc ps-6 text-n-slate-12"
          >
            <li>
              <strong class="font-semibold">{{ ti('SAIU.PESSOAL') }}</strong>
              {{ ti('SAIU.PESSOAL_TEXTO') }}
            </li>
            <li>
              <strong class="font-semibold">
                {{ ti('SAIU.OUTRA_PESSOA') }}
              </strong>
              {{ ti('SAIU.OUTRA_PESSOA_TEXTO') }}
            </li>
          </ul>
          <ComoMudarProfissional v-if="outrosAberto" />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'nao-confirmou'"
        data-nao-confirmou
        alerta
        :titulo="ti('NAO_CONFIRMOU.TITULO')"
        :texto="ti('NAO_CONFIRMOU.TEXTO')"
      >
        <ul
          class="flex flex-col gap-2 p-0 m-0 text-base leading-relaxed list-disc ps-6 text-n-slate-12"
        >
          <li>
            <strong class="font-semibold">
              {{ ti('NAO_CONFIRMOU.PESSOAL') }}
            </strong>
            {{ ti('NAO_CONFIRMOU.PESSOAL_TEXTO') }}
          </li>
          <li>
            <strong class="font-semibold">
              {{ ti('NAO_CONFIRMOU.PERMISSAO') }}
            </strong>
            {{ ti('NAO_CONFIRMOU.PERMISSAO_TEXTO') }}
          </li>
        </ul>
        <ComoMudarProfissional />
        <template #acoes>
          <BotaoDaJornada
            data-entrar-de-novo
            icone="i-ri-instagram-line"
            :rotulo="ti('SAIU.BOTAO')"
            @click="conectar"
          />
          <PedirAjudaAEquipe :prefixo="AJUDA" motivo="NAO_CONFIRMOU" discreto />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-else-if="estado === 'limite'"
        data-limite
        alerta
        :titulo="ti('LIMITE.TITULO')"
        :texto="admin ? ti('LIMITE.TEXTO') : ti('LIMITE.TEXTO_SEM_ADMIN')"
      >
        <template #acoes>
          <BotaoDaJornada
            v-if="admin"
            data-ver-o-plano
            :para="plano"
            :rotulo="ti('LIMITE.VER_PLANO')"
          />
          <BotaoDaJornada
            data-ver-os-canais
            :secundario="admin"
            :para="listaDeCanais"
            :rotulo="ti('LIMITE.VER_CANAIS')"
          />
        </template>
      </AvisoDaJornada>

      <template v-if="!naoConecta && noComeco">
        <p class="m-0 text-lg font-medium leading-relaxed text-n-slate-12">
          {{ ti('INICIO.QUEM') }}
        </p>
        <!-- O que vai acontecer, em ordem: números, não ✓, porque nada disso aconteceu ainda. -->
        <ol
          data-o-que-acontece
          :aria-label="ti('INICIO.PASSOS_NOME')"
          class="flex flex-col gap-3 p-0 m-0 list-none"
        >
          <li
            v-for="(passo, indice) in ['ABRE', 'CONFIRA', 'VOLTA']"
            :key="passo"
            class="flex items-start gap-3"
          >
            <span
              class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-7 bg-n-alpha-2 text-n-slate-12 ring-1 ring-inset ring-n-slate-6"
              aria-hidden="true"
            >
              {{ indice + 1 }}
            </span>
            <span class="text-base leading-relaxed text-n-slate-12 pt-0.5">
              {{ ti(`INICIO.${passo}`) }}
            </span>
          </li>
        </ol>

        <div class="flex flex-col gap-2">
          <button
            type="button"
            data-ver-o-que-libera
            :aria-expanded="liberaAberto"
            :aria-controls="idLibera"
            class="inline-flex items-center self-start gap-1.5 px-1 -ms-1 text-base font-semibold text-start underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="liberaAberto = !liberaAberto"
          >
            {{ ti('INICIO.VER_LIBERA') }}
            <span
              class="size-5"
              :class="
                liberaAberto ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
              "
              aria-hidden="true"
            />
          </button>
          <div
            v-if="liberaAberto"
            :id="idLibera"
            data-o-que-libera
            class="flex flex-col gap-2 p-4 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak sm:p-5"
          >
            <p class="m-0 text-base leading-relaxed text-n-slate-12">
              {{ ti('INICIO.UMA_LINHA') }}
            </p>
            <p class="m-0 mt-2 text-base font-semibold text-n-slate-12">
              {{ ti('INICIO.LIBERA.TITULO') }}
            </p>
            <ul
              class="flex flex-col gap-1 p-0 m-0 text-base leading-relaxed list-disc ps-6 text-n-slate-12"
            >
              <li>{{ ti('INICIO.LIBERA.LER') }}</li>
              <li>{{ ti('INICIO.LIBERA.PERFIL') }}</li>
            </ul>
            <p class="m-0 mt-2 text-base font-semibold text-n-slate-12">
              {{ ti('INICIO.LIBERA.NAO_TITULO') }}
            </p>
            <ul
              class="flex flex-col gap-1 p-0 m-0 text-base leading-relaxed list-disc ps-6 text-n-slate-12"
            >
              <li>{{ ti('INICIO.LIBERA.SENHA') }}</li>
              <li>{{ ti('INICIO.LIBERA.PUBLICAR') }}</li>
              <li>{{ ti('INICIO.LIBERA.POSTS') }}</li>
            </ul>
          </div>
        </div>

        <div
          data-profissional
          class="flex flex-col gap-1 p-4 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak sm:p-5"
        >
          <p class="m-0 text-base leading-relaxed text-n-slate-12">
            <strong class="font-semibold">
              {{ ti('INICIO.PROFISSIONAL') }}
            </strong>
            {{ ti('INICIO.PROFISSIONAL_QUAL') }}
          </p>
          <ComoMudarProfissional />
        </div>

        <div class="flex flex-col sm:flex-row">
          <BotaoDaJornada
            data-continuar-com-o-instagram
            icone="i-ri-instagram-line"
            :carregando="estado === 'abrindo'"
            :rotulo="
              estado === 'abrindo' ? ti('INICIO.ABRINDO') : ti('INICIO.BOTAO')
            "
            @click="conectar"
          />
        </div>
        <p
          v-if="estado === 'abrindo' && tentandoDeNovo"
          data-tentando-de-novo
          role="status"
          class="m-0 text-base text-n-slate-11"
        >
          {{ ti('INICIO.DE_NOVO') }}
        </p>
        <!-- Já há um Instagram aqui: uma nota depois do botão, e não um aviso antes dele. O servidor não duplica o canal,
             então ela só informa; o botão continua sendo a única coisa a fazer, como no começo de quem não tem. -->
        <div
          v-if="jaConectados.length"
          data-ja-tem
          class="flex items-start gap-2 text-base text-n-slate-11"
        >
          <span
            class="i-lucide-info size-5 shrink-0 mt-0.5"
            aria-hidden="true"
          />
          <p class="m-0 leading-relaxed">
            <strong class="font-semibold text-n-slate-12">
              {{
                jaConectados.length === 1
                  ? ti('INICIO.JA_TEM', { perfil: perfisJaConectados })
                  : ti('INICIO.JA_TEM_VARIOS', { perfis: perfisJaConectados })
              }}
            </strong>
            {{ ti('INICIO.JA_TEM_TEXTO') }}
            <router-link
              v-if="jaConectados.length === 1"
              :to="canalJaConectado"
              data-ver-o-canal
              class="inline-flex items-center font-semibold underline rounded min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            >
              {{ ti('INICIO.VER_CANAL') }}
            </router-link>
          </p>
        </div>
      </template>
    </section>
  </MolduraDaJornada>
</template>
