<script setup>
// #3911 — o Pronto do Instagram e do Facebook: o que ficou ligado (o canal, o perfil ou a Página, e quem atende) e um botão
// principal só, "Ver as conversas". Embaixo, o teste de verdade (alguém manda um "oi") e, se ele não chegar, o que conferir
// (no Instagram, o caminho no aplicativo que libera as mensagens para ferramentas conectadas) e o suporte. Sem ninguém marcado, a tela leva de volta a Quem
// atende. A tela fica olhando as conversas do canal: quando o "oi" chega, ela avisa sozinha; se nada chega em uns
// minutos, abre sozinha o "não chegou" com o caminho no aplicativo.
import { computed, ref, useId } from 'vue';
import { useI18n, I18nT } from 'vue-i18n';
import { useRoute } from 'vue-router';
import MolduraDaJornada from '../MolduraDaJornada.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../PedirAjudaAEquipe.vue';
import { ROTAS, ehInstagram, rotaDoPasso } from '../jornada';
import { canalDaMeta } from './metaDaJornada';
import { useConsultaNaTela } from './useConsultaNaTela';
import ConversationAPI from 'dashboard/api/inbox/conversation';
import { useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

const props = defineProps({
  caixa: { type: Object, required: true },
  quemAtende: { type: String, default: '' },
  semEquipe: { type: Boolean, default: false },
  // #4147: quem veio do agente para conectar volta a ele pelo botão principal: { rotulo, rota }.
  volta: { type: Object, default: null },
});

const { t } = useI18n();
const route = useRoute();
const canal = computed(() => canalDaMeta(props.caixa));
const perfil = computed(() => canal.value.perfil);
const instagram = computed(() => canal.value.chave === 'instagram');
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const ti = (chave, valores) => t(`${canal.value.textos}.${chave}`, valores);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const tk = chave => t(`CANAIS_DE_ATENDIMENTO.CONECTAR.PRONTO.${chave}`);

// O nome do canal nasce do perfil: quando são o mesmo, o resumo mostra só o perfil.
const mostraCanal = computed(
  () =>
    props.caixa.name &&
    ![props.caixa.name, `@${props.caixa.name}`].includes(perfil.value)
);
const naoChegouAberto = ref(false);
const idNaoChegou = useId();

// Olhar as conversas, como o sinal do site: a cada 10 s por 15 min e depois a cada minuto, porque a tela promete avisar
// sozinha. O número sobe quando nasce uma conversa nova no canal (o primeiro "oi" de alguém). Aos 3 min sem nada, abre o
// "não chegou", uma vez só, e nunca depois de a pessoa abrir ou fechar por conta própria.
const A_CADA = 10 * 1000;
const JANELA = 15 * 60 * 1000;
const DEVAGAR = 60 * 1000;
const ABRE_AJUDA = 3 * 60 * 1000;
const chegou = ref('');
// A contagem só vale para quem vê todas as conversas (o administrador): para os outros, ela pode ficar em zero com o
// "oi" já em Conversas, e a tela diria que não chegou.
const papel = useMapGetter('getCurrentRole');
const olhando = computed(
  () => !props.semEquipe && papel.value === 'administrator'
);
let antes = null;
let comeco = 0;
let abriuAjuda = false;
const alternarAjuda = () => {
  abriuAjuda = true;
  naoChegouAberto.value = !naoChegouAberto.value;
};
const olhar = async () => {
  comeco = comeco || Date.now();
  const { data } = await ConversationAPI.meta({
    inboxId: props.caixa.id,
    status: 'all',
  });
  const quantas = Number(data?.meta?.all_count || 0);
  if (antes === null) antes = quantas;
  if (quantas > antes) {
    chegou.value = antes === 0 ? 'CHEGOU' : 'CHEGOU_NOVA';
    naoChegouAberto.value = false;
  } else if (!abriuAjuda && Date.now() - comeco > ABRE_AJUDA) {
    abriuAjuda = true;
    naoChegouAberto.value = true;
  }
};
useConsultaNaTela(olhar, {
  intervalo: tempo => (tempo < JANELA ? A_CADA : DEVAGAR),
  vale: () => olhando.value && !chegou.value,
});

const verConversas = computed(() => ({
  name: 'inbox_dashboard',
  params: { accountId: route.params.accountId, inbox_id: props.caixa.id },
}));
const configuracoes = computed(() => ({
  name: 'settings_inbox_show',
  params: { accountId: route.params.accountId, inboxId: props.caixa.id },
}));
const outroCanal = computed(() => ({
  name: 'settings_inbox_new',
  params: { accountId: route.params.accountId },
}));
// Quem conectou a Página costuma ter o Instagram da mesma empresa: o Pronto do Facebook leva até ele, quando a conta pode
// conectar e ainda não tem nenhum. Nos outros casos, o passo opcional é ajustar o canal.
const { isMetaInboxCreationDisabled, isCloudFeatureEnabled } = useAccount();
const getInboxes = useMapGetter('inboxes/getInboxes');
const faltaOInstagram = computed(
  () =>
    !instagram.value &&
    !isMetaInboxCreationDisabled.value &&
    isCloudFeatureEnabled(FEATURE_FLAGS.CHANNEL_INSTAGRAM) &&
    !!window.chatwootConfig?.instagramAppId &&
    !(getInboxes.value || []).some(ehInstagram)
);
const seQuiser = computed(() =>
  faltaOInstagram.value
    ? {
        chave: 'instagram',
        icone: 'i-ri-instagram-line',
        para: {
          name: 'settings_inboxes_page_channel',
          params: { accountId: route.params.accountId, sub_page: 'instagram' },
        },
        titulo: ti('PRONTO.INSTAGRAM_TITULO'),
        texto: ti('PRONTO.INSTAGRAM_TEXTO'),
      }
    : {
        chave: 'ajustar',
        icone: 'i-lucide-sliders-horizontal',
        para: configuracoes.value,
        titulo: tk('PROXIMOS.AJUSTAR.TITULO'),
        texto: tk('PROXIMOS.AJUSTAR.TEXTO'),
      }
);
</script>

<template>
  <MolduraDaJornada
    :passo="semEquipe ? 3 : 4"
    :canal="canal.chave"
    :titulo="semEquipe ? tk('SEM_EQUIPE.TITULO') : ti('PRONTO.TITULO')"
    :pendentes="semEquipe ? [2] : []"
  >
    <template #apoio>
      <p>{{ semEquipe ? ti('PRONTO.APOIO_FALTA') : ti('PRONTO.APOIO') }}</p>
    </template>

    <section
      data-pronto-da-meta
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <AvisoDaJornada
        v-if="semEquipe"
        data-sem-equipe
        alerta
        icone="i-lucide-users"
        :titulo="tk('SEM_EQUIPE.AVISO_TITULO')"
        :texto="tk('SEM_EQUIPE.AVISO_TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-escolher-quem-atende
            icone="i-lucide-users"
            :para="rotaDoPasso(route, ROTAS.QUEM)"
            :rotulo="tk('SEM_EQUIPE.ESCOLHER')"
          />
        </template>
      </AvisoDaJornada>

      <dl
        data-resumo
        class="grid grid-cols-1 p-0 py-1 m-0 rounded-2xl bg-n-alpha-1 sm:gap-3 sm:py-0 sm:bg-transparent"
        :class="
          ['sm:grid-cols-1', 'sm:grid-cols-2', 'sm:grid-cols-3'][
            [mostraCanal, quemAtende].filter(Boolean).length
          ]
        "
      >
        <div
          v-if="mostraCanal"
          data-canal
          class="flex flex-col gap-0.5 px-4 py-2 sm:gap-1 sm:p-4 sm:rounded-2xl sm:bg-n-alpha-1"
        >
          <dt class="text-sm text-n-slate-11">{{ tk('RESUMO.CANAL') }}</dt>
          <dd
            class="m-0 text-base font-semibold break-words sm:text-lg text-n-slate-12"
          >
            {{ caixa.name }}
          </dd>
        </div>
        <div
          class="flex flex-col gap-0.5 px-4 py-2 sm:gap-1 sm:p-4 sm:rounded-2xl sm:bg-n-alpha-1"
        >
          <dt class="text-sm text-n-slate-11">{{ ti('PRONTO.PERFIL') }}</dt>
          <dd
            class="m-0 text-base font-semibold break-all sm:text-lg text-n-slate-12"
          >
            {{ perfil }}
          </dd>
        </div>
        <div
          v-if="quemAtende"
          data-quem
          class="flex flex-col gap-0.5 px-4 py-2 sm:gap-1 sm:p-4 sm:rounded-2xl sm:bg-n-alpha-1"
        >
          <dt class="text-sm text-n-slate-11">{{ tk('RESUMO.QUEM') }}</dt>
          <dd
            class="m-0 text-base font-semibold break-words sm:text-lg text-n-slate-12"
          >
            {{ quemAtende }}
          </dd>
        </div>
      </dl>

      <div class="flex flex-col gap-3 sm:flex-row">
        <BotaoDaJornada
          v-if="volta"
          data-voltar-ao-agente
          seta
          :para="volta.rota"
          :rotulo="volta.rotulo"
        />
        <BotaoDaJornada
          data-ver-conversas
          :secundario="semEquipe || Boolean(volta)"
          :seta="!semEquipe && !volta"
          :para="verConversas"
          :rotulo="tk('VER_CONVERSAS')"
        />
        <BotaoDaJornada
          v-if="!semEquipe && !volta"
          data-outro-canal
          secundario
          icone="i-lucide-plus"
          :para="outroCanal"
          :rotulo="tk('OUTRO_CANAL')"
        />
      </div>

      <div
        data-conferir
        class="flex flex-col gap-3 pt-5 border-t border-n-weak"
      >
        <p class="m-0 text-base font-semibold text-n-slate-12">
          {{ ti('PRONTO.CONFERIR') }}
        </p>
        <!-- A região de anúncio existe e está à vista antes do "oi", com o texto do teste: quando o aviso verde entra no
             lugar dele, o leitor de tela lê a mudança. -->
        <div role="status" class="flex flex-col gap-3">
          <AvisoDaJornada
            v-if="chegou"
            data-chegou
            tom="verde"
            icone="i-lucide-check"
            :titulo="ti(`PRONTO.${chegou}`)"
            :texto="ti('PRONTO.CHEGOU_TEXTO')"
          />
          <template v-else>
            <p class="m-0 text-base leading-relaxed text-n-slate-12">
              {{ ti('PRONTO.TESTE', { perfil }) }}
            </p>
            <p
              v-if="olhando"
              data-esperando
              class="flex items-center gap-2 m-0 text-base text-n-slate-11"
            >
              <span
                class="i-lucide-loader-circle size-4 shrink-0 animate-spin motion-reduce:animate-none"
                aria-hidden="true"
              />
              {{ ti('PRONTO.ESPERANDO') }}
            </p>
          </template>
        </div>
        <button
          v-if="!chegou"
          type="button"
          data-nao-chegou
          :aria-expanded="naoChegouAberto"
          :aria-controls="idNaoChegou"
          class="inline-flex items-center self-start gap-1.5 px-1 -ms-1 text-base font-semibold text-start underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="alternarAjuda"
        >
          {{ ti('PRONTO.NAO_CHEGOU') }}
          <span
            class="size-5"
            :class="
              naoChegouAberto ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'
            "
            aria-hidden="true"
          />
        </button>
        <div
          v-if="naoChegouAberto"
          :id="idNaoChegou"
          class="flex flex-col gap-3 p-4 rounded-2xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak sm:p-5"
        >
          <p
            v-if="instagram"
            class="m-0 text-base leading-relaxed text-n-slate-12"
          >
            {{ ti(olhando ? 'PRONTO.ESPERE' : 'PRONTO.ESPERE_SEM_AVISO') }}
          </p>
          <ol
            v-if="instagram"
            class="flex flex-col gap-2 p-0 m-0 text-base leading-relaxed list-decimal ps-6 text-n-slate-12"
          >
            <li>
              <I18nT
                keypath="CONECTAR_META.INSTAGRAM.PRONTO.MENSAGENS"
                tag="span"
              >
                <template #lugar>
                  <strong class="font-semibold">
                    {{ ti('PRONTO.MENSAGENS_LUGAR') }}
                  </strong>
                </template>
              </I18nT>
            </li>
            <li>
              <I18nT
                keypath="CONECTAR_META.INSTAGRAM.PRONTO.FERRAMENTAS"
                tag="span"
              >
                <template #lugar>
                  <strong class="font-semibold">
                    {{ ti('PRONTO.FERRAMENTAS_LUGAR') }}
                  </strong>
                </template>
                <template #opcao>
                  <strong class="font-semibold">
                    {{ ti('PRONTO.FERRAMENTAS_OPCAO') }}
                  </strong>
                </template>
              </I18nT>
            </li>
            <li>{{ ti('PRONTO.DE_NOVO') }}</li>
          </ol>
          <p v-else class="m-0 text-base leading-relaxed text-n-slate-12">
            {{
              ti(
                olhando
                  ? 'PRONTO.DE_OUTRA_PESSOA'
                  : 'PRONTO.DE_OUTRA_PESSOA_SEM_AVISO'
              )
            }}
          </p>
          <p class="m-0 text-base leading-relaxed text-n-slate-12">
            {{ ti('PRONTO.AINDA_NAO') }}
          </p>
          <PedirAjudaAEquipe
            :prefixo="`${canal.textos}.AJUDA`"
            motivo="TESTE"
            :caixa="caixa"
            discreto
          />
        </div>
      </div>

      <div class="flex flex-col gap-3">
        <p class="m-0 text-base font-semibold text-n-slate-11">
          {{ tk('SE_QUISER') }}
        </p>
        <router-link
          :to="seQuiser.para"
          :data-se-quiser="seQuiser.chave"
          class="flex items-start gap-3 p-4 transition rounded-2xl bg-n-alpha-1 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 sm:max-w-md"
        >
          <span
            class="size-5 shrink-0 text-n-slate-11 mt-0.5"
            :class="seQuiser.icone"
            aria-hidden="true"
          />
          <span class="flex flex-col gap-1">
            <span class="text-base font-semibold text-n-slate-12">
              {{ seQuiser.titulo }}
            </span>
            <span class="text-base text-n-slate-11">
              {{ seQuiser.texto }}
            </span>
          </span>
          <span
            class="i-lucide-chevron-right size-5 shrink-0 ms-auto text-n-slate-11 mt-0.5 rtl:rotate-180"
            aria-hidden="true"
          />
        </router-link>
      </div>
    </section>
  </MolduraDaJornada>
</template>
