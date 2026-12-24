<script setup>
// #3910 — o Pronto do chat do site, em três jeitos. No site (visto, ou a pessoa disse que vê o botão): um botão principal,
// "Ver as conversas", e o teste de verdade em "Se quiser". Mandou o código e seguiu: não pede de novo o que ela fez, só
// deixa "Mandar de novo" na linha do site. Nada mandado: o que falta, com o botão que resolve (mandar dali mesmo) e
// "Eu mesmo coloco", que volta aos três passos. Sem ninguém marcado, o aviso leva de volta a Quem atende.
import { computed, ref, toRef } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import MolduraDaJornada from '../MolduraDaJornada.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import { ROTAS, rotaDoPasso } from '../jornada';
import { vistoNoMesmoSite } from './enderecoDoSite';
import { useMensagemDoSite } from './useMensagemDoSite';
import { useSinalDoSite } from './useSinalDoSite';

const props = defineProps({
  caixa: { type: Object, required: true },
  quemAtende: { type: String, default: '' },
  semEquipe: { type: Boolean, default: false },
  // #4147: quem veio do agente para conectar volta a ele pelo botão principal: { rotulo, rota }.
  volta: { type: Object, default: null },
});

const { t } = useI18n();
const route = useRoute();
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tp = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.PRONTO.${chave}`, valores);

const { site, linkDoSite, mensagem, abrirNoWhatsapp } = useMensagemDoSite(
  toRef(props, 'caixa')
);

// O que aconteceu com o código vem da parte 2 (`site` no endereço); mandar daqui também conta.
const mandouAqui = ref(false);
const noSite = computed(
  () => vistoNoMesmoSite(props.caixa) || route.query.site === 'visto'
);
const mandouPor = computed(() => {
  if (mandouAqui.value) return 'whatsapp';
  return ['whatsapp', 'email'].includes(route.query.site)
    ? route.query.site
    : '';
});
// O chat pode aparecer com a pessoa nesta tela (quem cuida do site colou agora): o Pronto fica verde sozinho.
useSinalDoSite(() => props.caixa.id, { chegou: () => noSite.value });

const jeito = computed(() => {
  if (noSite.value) return 'NO_SITE';
  return mandouPor.value ? 'MANDOU' : 'FALTA';
});
const TEXTOS = {
  NO_SITE: { titulo: 'TITULO', apoio: 'APOIO' },
  MANDOU: { titulo: 'TITULO_MANDOU', apoio: 'APOIO_MANDOU' },
  FALTA: { titulo: 'TITULO_FALTA', apoio: 'APOIO_FALTA' },
};
const linhaDoSite = computed(() => {
  if (jeito.value === 'NO_SITE') return tp('SITE_VISTO');
  if (jeito.value === 'FALTA') return tp('SITE_CRIADO');
  return mandouPor.value === 'email'
    ? tp('SITE_MANDADO_EMAIL')
    : tp('SITE_MANDADO_WHATSAPP');
});

const mandar = () => {
  abrirNoWhatsapp(mensagem.value);
  mandouAqui.value = true;
};
// O e-mail de quem cuida do site está na parte 2: "Mandar de novo" por e-mail volta para lá.
const voltarParaMandar = computed(() => rotaDoPasso(route, ROTAS.CONECTAR));
const euMesmo = computed(() => ({
  ...voltarParaMandar.value,
  query: { ...voltarParaMandar.value.query, modo: 'eu' },
}));

const verConversas = computed(() => ({
  name: 'inbox_dashboard',
  params: { accountId: route.params.accountId, inbox_id: props.caixa.id },
}));
const aparencia = computed(() => ({
  name: 'settings_inbox_show',
  params: {
    accountId: route.params.accountId,
    inboxId: props.caixa.id,
    tab: 'no-seu-site',
  },
}));
// Sem o código no site nem mandado, ninguém fala com o agente por ali: o que falta vem primeiro.
const voltaAgora = computed(() =>
  jeito.value === 'FALTA' ? null : props.volta
);
const pendentes = computed(() => [
  ...(noSite.value ? [] : [1]),
  ...(props.semEquipe ? [2] : []),
]);

const ELO =
  'inline-flex items-start gap-2 px-1 -mx-1 text-base font-semibold underline rounded-lg text-start min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11';
</script>

<template>
  <MolduraDaJornada
    :passo="noSite && !semEquipe ? 4 : 3"
    canal="website"
    :caixa-do-logo="caixa"
    :titulo="tp(TEXTOS[jeito].titulo)"
    :pendentes="pendentes"
  >
    <template #apoio>
      <p>
        {{
          tp(
            jeito === 'MANDOU' && mandouPor === 'email'
              ? 'APOIO_MANDOU_EMAIL'
              : TEXTOS[jeito].apoio
          )
        }}
      </p>
    </template>

    <section
      data-pronto-do-site
      :data-jeito="jeito"
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <AvisoDaJornada
        v-if="semEquipe"
        data-sem-equipe
        alerta
        icone="i-lucide-users"
        :titulo="
          $t('CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.SEM_EQUIPE.AVISO_TITULO')
        "
        :texto="
          $t('CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.SEM_EQUIPE.AVISO_TEXTO')
        "
      >
        <template #acoes>
          <BotaoDaJornada
            data-escolher-quem-atende
            icone="i-lucide-users"
            :para="rotaDoPasso(route, ROTAS.QUEM)"
            :rotulo="
              $t('CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.SEM_EQUIPE.ESCOLHER')
            "
          />
        </template>
      </AvisoDaJornada>

      <AvisoDaJornada
        v-if="jeito === 'FALTA'"
        data-falta-o-codigo
        icone="i-lucide-globe"
        :titulo="tp('FALTA_AVISO')"
        :texto="tp('FALTA_TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-mandar-o-codigo
            icone="i-ri-whatsapp-line"
            :rotulo="tp('MANDAR')"
            @click="mandar"
          />
          <router-link
            data-eu-mesmo
            :to="euMesmo"
            :class="ELO"
            class="self-start sm:items-center sm:self-center sm:ml-2"
          >
            {{ tp('EU_MESMO') }}
          </router-link>
        </template>
      </AvisoDaJornada>

      <ul data-resumo class="flex flex-col gap-4 p-0 m-0 list-none">
        <li class="flex items-start gap-3" data-linha-do-site>
          <span
            class="grid rounded-xl place-items-center size-10 shrink-0"
            :class="
              noSite
                ? 'bg-n-teal-3 text-n-teal-11'
                : 'bg-n-amber-3 text-n-amber-11'
            "
            aria-hidden="true"
          >
            <span
              :class="noSite ? 'i-lucide-circle-check' : 'i-lucide-globe'"
              class="size-5"
            />
          </span>
          <span class="flex flex-col min-w-0">
            <b class="text-base font-semibold break-words text-n-slate-12">
              {{ site }}
            </b>
            <span class="text-sm text-n-slate-11">{{ linhaDoSite }}</span>
            <router-link
              v-if="jeito === 'MANDOU' && mandouPor === 'email'"
              data-mandar-de-novo
              :to="voltarParaMandar"
              :class="ELO"
              class="self-start"
            >
              {{ tp('MANDAR_DE_NOVO') }}
            </router-link>
            <button
              v-else-if="jeito === 'MANDOU'"
              type="button"
              data-mandar-de-novo
              :class="ELO"
              class="self-start"
              @click="mandar"
            >
              {{ tp('MANDAR_DE_NOVO') }}
            </button>
          </span>
        </li>
        <li v-if="quemAtende" class="flex items-start gap-3" data-quem>
          <span
            class="grid rounded-xl place-items-center size-10 shrink-0 bg-n-teal-3 text-n-teal-11"
            aria-hidden="true"
          >
            <span class="i-lucide-users size-5" />
          </span>
          <span class="flex flex-col min-w-0">
            <b class="text-base font-semibold break-words text-n-slate-12">
              {{ quemAtende }}
            </b>
            <span class="text-sm text-n-slate-11">{{ tp('QUEM') }}</span>
          </span>
        </li>
      </ul>

      <div class="flex flex-col gap-3 sm:flex-row">
        <BotaoDaJornada
          v-if="voltaAgora"
          data-voltar-ao-agente
          seta
          :para="voltaAgora.rota"
          :rotulo="voltaAgora.rotulo"
        />
        <BotaoDaJornada
          data-ver-conversas
          :secundario="jeito === 'FALTA' || semEquipe || Boolean(voltaAgora)"
          :seta="jeito !== 'FALTA' && !semEquipe && !voltaAgora"
          :para="verConversas"
          :rotulo="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.VER_CONVERSAS')"
        />
      </div>

      <div class="flex flex-col items-start gap-1 pt-5 border-t border-n-weak">
        <p class="m-0 mb-1 text-base font-semibold text-n-slate-11">
          {{ tp('SE_QUISER') }}
        </p>
        <a
          v-if="noSite"
          data-testar
          :href="linkDoSite"
          target="_blank"
          rel="noopener noreferrer"
          :class="ELO"
        >
          <span
            class="i-lucide-external-link size-4 mt-1 shrink-0"
            aria-hidden="true"
          />
          {{ tp('TESTAR') }}
        </a>
        <router-link data-aparencia :to="aparencia" :class="ELO">
          <span
            class="i-lucide-paintbrush size-4 mt-1 shrink-0"
            aria-hidden="true"
          />
          {{ tp('APARENCIA') }}
        </router-link>
      </div>
    </section>
  </MolduraDaJornada>
</template>
