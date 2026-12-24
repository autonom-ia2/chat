<script setup>
// #3793 PR 5 — o Pronto do e-mail: o que ficou ligado (o canal, o endereço e quem atende) e um botão principal só, "Ver
// as conversas". Embaixo, o que dá para fazer se quiser: um teste de verdade (escrever de outro e-mail) e ajustar o
// canal. Sem ninguém marcado, a tela diz isso e leva de volta a Quem atende.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import MolduraDaJornada from '../MolduraDaJornada.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import { ROTAS, rotaDoPasso } from '../jornada';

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
const tp = (chave, valores) => t(`CONECTAR_EMAIL.PRONTO.${chave}`, valores);

const endereco = computed(() => props.caixa.email || '');
const verConversas = computed(() => ({
  name: 'inbox_dashboard',
  params: { accountId: route.params.accountId, inbox_id: props.caixa.id },
}));
const configuracoes = computed(() => ({
  name: 'settings_inbox_show',
  params: { accountId: route.params.accountId, inboxId: props.caixa.id },
}));
</script>

<template>
  <MolduraDaJornada
    :passo="semEquipe ? 3 : 4"
    email
    :titulo="semEquipe ? tp('TITULO_SEM_EQUIPE') : tp('TITULO')"
    :pendentes="semEquipe ? [2] : []"
  >
    <template #apoio>
      <p>{{ tp('APOIO') }}</p>
    </template>

    <section
      data-pronto-do-email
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

      <dl
        data-resumo
        class="grid grid-cols-1 p-0 py-1 m-0 rounded-2xl bg-n-alpha-1 sm:gap-3 sm:py-0 sm:bg-transparent"
        :class="quemAtende ? 'sm:grid-cols-3' : 'sm:grid-cols-2'"
      >
        <div
          class="flex flex-col gap-0.5 px-4 py-2 sm:gap-1 sm:p-4 sm:rounded-2xl sm:bg-n-alpha-1"
        >
          <dt class="text-sm text-n-slate-11">{{ tp('RESUMO.CANAL') }}</dt>
          <dd
            class="m-0 text-base sm:text-lg font-semibold break-words text-n-slate-12"
          >
            {{ caixa.name }}
          </dd>
        </div>
        <div
          class="flex flex-col gap-0.5 px-4 py-2 sm:gap-1 sm:p-4 sm:rounded-2xl sm:bg-n-alpha-1"
        >
          <dt class="text-sm text-n-slate-11">{{ tp('RESUMO.EMAIL') }}</dt>
          <dd
            class="m-0 text-base sm:text-lg font-semibold break-all text-n-slate-12"
          >
            {{ endereco }}
          </dd>
        </div>
        <div
          v-if="quemAtende"
          class="flex flex-col gap-0.5 px-4 py-2 sm:gap-1 sm:p-4 sm:rounded-2xl sm:bg-n-alpha-1"
          data-quem
        >
          <dt class="text-sm text-n-slate-11">{{ tp('RESUMO.QUEM') }}</dt>
          <dd
            class="m-0 text-base sm:text-lg font-semibold break-words text-n-slate-12"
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
          :rotulo="tp('VER_CONVERSAS')"
        />
        <BotaoDaJornada
          v-if="!semEquipe && !volta"
          data-outro-canal
          secundario
          icone="i-lucide-plus"
          :para="{
            name: 'settings_inbox_new',
            params: { accountId: route.params.accountId },
          }"
          :rotulo="tp('OUTRO_CANAL')"
        />
      </div>

      <div class="flex flex-col gap-3 pt-4 border-t border-n-weak">
        <p class="m-0 text-base font-semibold text-n-slate-11">
          {{ tp('SE_QUISER') }}
        </p>
        <ul class="grid grid-cols-1 gap-3 p-0 m-0 list-none sm:grid-cols-2">
          <li
            class="flex items-start gap-3 p-4 rounded-2xl ring-1 ring-inset ring-n-weak"
            data-teste
          >
            <span
              class="i-lucide-send size-5 shrink-0 text-n-slate-11 mt-0.5"
              aria-hidden="true"
            />
            <span class="flex flex-col gap-1">
              <span class="text-base font-semibold text-n-slate-12">{{
                tp('TESTE.TITULO')
              }}</span>
              <span class="text-base break-words text-n-slate-11">{{
                tp('TESTE.TEXTO', { email: endereco })
              }}</span>
            </span>
          </li>
          <li>
            <router-link
              :to="configuracoes"
              data-ajustar
              class="flex items-start h-full gap-3 p-4 transition rounded-2xl bg-n-alpha-1 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
            >
              <span
                class="i-lucide-settings-2 size-5 shrink-0 text-n-slate-11 mt-0.5"
                aria-hidden="true"
              />
              <span class="flex flex-col gap-1">
                <span class="text-base font-semibold text-n-slate-12">{{
                  tp('AJUSTAR.TITULO')
                }}</span>
                <span class="text-base text-n-slate-11">{{
                  tp('AJUSTAR.TEXTO')
                }}</span>
              </span>
              <span
                class="i-lucide-chevron-right size-5 shrink-0 ms-auto text-n-slate-11 mt-0.5 rtl:rotate-180"
                aria-hidden="true"
              />
            </router-link>
          </li>
        </ul>
      </div>
    </section>
  </MolduraDaJornada>
</template>
