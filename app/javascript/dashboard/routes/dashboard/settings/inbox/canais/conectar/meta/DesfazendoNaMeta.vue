<script setup>
// #3911 — Quem atende enquanto o canal do perfil (ou da Página) errado está sendo apagado. O servidor apaga num trabalho em segundo
// plano, e a página só vai para o Instagram depois de o canal sumir: antes disso, a volta com o mesmo perfil reaproveitaria
// o canal que está saindo. Até 3 min, a tela segue sozinha para o Instagram. Depois, diz que está levando mais tempo,
// continua conferindo enquanto estiver aberta e, quando termina, mostra o botão: abrir o Instagram sozinha minutos depois
// assustaria. No Facebook, quem abre a janela é sempre a pessoa (o navegador bloqueia a que abre sozinha): a tela só volta
// ao começo, que já diz o que tocar.
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n, I18nT } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import InboxesAPI from 'dashboard/api/inboxes';
import MolduraDaJornada from '../MolduraDaJornada.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../PedirAjudaAEquipe.vue';
import { esquecerCanalSaindo, marcarQueSaiu } from './canalSaindo';
import { canalDaMeta } from './metaDaJornada';
import { useConsultaNaTela } from './useConsultaNaTela';

const props = defineProps({
  // O canal que está saindo, como em `canalSaindo`: { caixa, desde, saiu }.
  saindo: { type: Object, required: true },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const canal = computed(() => canalDaMeta(props.saindo.caixa));
const perfil = computed(() => canal.value.perfil);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const ti = (chave, valores) => t(`${canal.value.textos}.${chave}`, valores);

const DEMORANDO = 30 * 1000;
const SEGUE_SOZINHA = 3 * 60 * 1000;
const DEVAGAR = 18 * 60 * 1000;
const haQuanto = () => Date.now() - props.saindo.desde;
const passou = ref(haQuanto());
// 'saindo' | 'demorando' | 'ainda' | 'saiu'
const fase = computed(() => {
  if (props.saindo.saiu) return 'saiu';
  if (passou.value >= SEGUE_SOZINHA) return 'ainda';
  return passou.value >= DEMORANDO ? 'demorando' : 'saindo';
});

// A fase nova é um aviso novo: o foco vai ao título dele, e o leitor de tela lê o que mudou.
const quadro = ref(null);
watch(fase, async () => {
  await nextTick();
  quadro.value?.querySelector('[data-aviso-titulo]')?.focus();
});

// Primeiro sai da tela, depois esquece o canal e atualiza a lista: antes disso, esta tela viraria "canal não encontrado".
const entrarDeNovo = async () => {
  const { id } = props.saindo.caixa;
  await router.replace({
    name: 'settings_inboxes_page_channel',
    params: { accountId: route.params.accountId, sub_page: canal.value.chave },
    query: { de_novo: '1' },
  });
  esquecerCanalSaindo(id);
  store.dispatch('inboxes/get');
};

const intervalo = () => {
  if (haQuanto() < SEGUE_SOZINHA) return 2 * 1000;
  return haQuanto() < DEVAGAR ? 10 * 1000 : 60 * 1000;
};
const conferir = async ({ naTela }) => {
  const { id } = props.saindo.caixa;
  passou.value = haQuanto();
  const { data } = await InboxesAPI.get();
  // Quem saiu da tela no meio da consulta não é levado ao Instagram.
  if (!naTela() || !Array.isArray(data?.payload)) return;
  if (data.payload.some(caixa => caixa.id === id)) return;
  passou.value = haQuanto();
  if (fase.value === 'ainda' && canal.value.chave === 'instagram')
    marcarQueSaiu(id);
  else await entrarDeNovo();
};
useConsultaNaTela(conferir, {
  intervalo,
  vale: () => !props.saindo.saiu,
});

const listaDeCanais = computed(() => ({
  name: 'settings_inbox_list',
  params: { accountId: route.params.accountId },
}));
</script>

<template>
  <MolduraDaJornada :passo="1" :canal="canal.chave" :titulo="ti('TROCA.TELA')">
    <template #apoio>
      <p>
        {{
          fase === 'saiu'
            ? ti('TROCA.TELA_APOIO_SAIU')
            : ti('TROCA.TELA_APOIO', { perfil })
        }}
      </p>
    </template>

    <section
      ref="quadro"
      data-desfazendo-na-meta
      :data-fase="fase"
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <AvisoDaJornada
        v-if="fase === 'saiu'"
        tom="verde"
        :titulo="ti('TROCA.APAGOU', { perfil })"
        :texto="ti('TROCA.APAGOU_TEXTO')"
      >
        <I18nT
          :keypath="`${canal.textos}.TROCA.DICA`"
          tag="p"
          class="m-0 text-base leading-relaxed text-n-slate-12"
        >
          <template #perfil>{{ perfil }}</template>
          <template #trocar>
            <strong class="font-semibold">{{ ti('TROCA.TROCAR') }}</strong>
          </template>
        </I18nT>
        <template #acoes>
          <BotaoDaJornada
            data-entrar-de-novo
            :icone="canal.icone"
            :rotulo="ti('INICIO.BOTAO')"
            @click="entrarDeNovo"
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="fase === 'ainda'"
        tom="azul"
        girando
        :titulo="ti('TROCA.AINDA', { perfil })"
        :texto="ti('TROCA.AINDA_TEXTO')"
      >
        <template #anunciado>
          <p data-se-sair class="m-0 text-base leading-relaxed text-n-slate-12">
            {{ ti('TROCA.AINDA_SAIR', { perfil }) }}
          </p>
        </template>
        <template #acoes>
          <BotaoDaJornada
            data-voltar-aos-canais
            secundario
            :para="listaDeCanais"
            :rotulo="ti('FORA.VOLTAR')"
          />
          <PedirAjudaAEquipe
            :prefixo="`${canal.textos}.AJUDA`"
            motivo="NAO_DESFEZ"
            :caixa="saindo.caixa"
            discreto
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else
        tom="azul"
        girando
        :titulo="ti('TROCA.SAINDO', { perfil })"
        :texto="
          fase === 'demorando'
            ? ti('TROCA.DEMORANDO')
            : ti('TROCA.SAINDO_TEXTO')
        "
      />
    </section>
  </MolduraDaJornada>
</template>
