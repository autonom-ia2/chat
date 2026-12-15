<script setup>
// #3911 — em Quem atende, o aviso verde "O @perfil conectou" (ou "A Página X conectou") e, para quem entrou com o errado,
// "Não é este perfil?". A janela explica o que acontece: desfaz o canal que acabou de nascer e leva ao Instagram ou ao
// Facebook de novo. No Instagram, já com a dica do que tocar lá ("Trocar de conta"); a do Facebook ("Editar acesso")
// aparece na tela seguinte, na hora de usar.
// Só desfaz canal sem conversas, e só o administrador (o único que vê todas): com conversas, o link leva ao suporte em
// vez de apagar. Com a equipe carregando ou com outro pedido no canal (`ocupado`), o link espera: senão a tela seguiria ao
// Pronto de um canal que está sendo apagado. Pedido aceito, o canal fica marcado como saindo e a espera é de Quem atende
// (`DesfazendoInstagram`), no lugar desta tela.
import { computed, onMounted, ref } from 'vue';
import { useI18n, I18nT } from 'vue-i18n';
import InboxesAPI from 'dashboard/api/inboxes';
import ConversationAPI from 'dashboard/api/inbox/conversation';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import PedirAjudaAEquipe from '../PedirAjudaAEquipe.vue';
import { useMapGetter } from 'dashboard/composables/store';
import {
  liberarCanal,
  marcarCanalSaindo,
  ocuparCanal,
  pedidoNoCanal,
} from './canalSaindo';
import { canalDaMeta } from './metaDaJornada';

const props = defineProps({
  caixa: { type: Object, required: true },
  ocupado: { type: Boolean, default: false },
});

const { t } = useI18n();
const canal = computed(() => canalDaMeta(props.caixa));
const perfil = computed(() => canal.value.perfil);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const ti = (chave, valores) => t(`${canal.value.textos}.${chave}`, valores);
const ajuda = computed(() => `${canal.value.textos}.AJUDA`);
// A contagem de conversas só vale para quem vê todas: o administrador. Quem apaga canais por uma função personalizada
// pode não ver as conversas deste canal, e a conta daria zero; para essa pessoa, o link não aparece.
const papel = useMapGetter('getCurrentRole');
const podeDesfazer = computed(() => papel.value === 'administrator');

// '' (ainda não sabe) | 'sem' | 'com': se o canal já recebeu conversas. Sem saber, o link não aparece.
const conversas = ref('');
const contarConversas = async () => {
  const { data } = await ConversationAPI.meta({
    inboxId: props.caixa.id,
    status: 'all',
  });
  return Number(data?.meta?.all_count || 0);
};
onMounted(async () => {
  if (!podeDesfazer.value) return;
  try {
    conversas.value = (await contarConversas()) ? 'com' : 'sem';
  } catch {
    conversas.value = '';
  }
});

const janela = ref(null);
// 'pergunta' | 'desfazendo' | 'nao-desfez' | 'tem-conversas'
const passo = ref('pergunta');
const abrir = () => {
  passo.value = conversas.value === 'com' ? 'tem-conversas' : 'pergunta';
  janela.value?.open();
};
const fechar = () => janela.value?.close();

const desfazer = async () => {
  const { caixa } = props;
  if (pedidoNoCanal(caixa.id)) return;
  ocuparCanal(caixa.id, 'desfazendo');
  passo.value = 'desfazendo';
  try {
    // Conferido de novo na hora: uma conversa pode ter chegado depois que a tela abriu.
    if (await contarConversas()) {
      conversas.value = 'com';
      passo.value = 'tem-conversas';
      return;
    }
    // 404: um pedido anterior já apagou o canal, e a resposta dele se perdeu no caminho.
    await InboxesAPI.delete(caixa.id).catch(erro => {
      if (erro?.response?.status !== 404) throw erro;
    });
    marcarCanalSaindo(caixa);
  } catch {
    passo.value = 'nao-desfez';
  } finally {
    liberarCanal(caixa.id);
  }
};
</script>

<template>
  <AvisoDaJornada
    data-conexao="conectou"
    tom="verde"
    :titulo="ti('QUEM.CONECTOU', { perfil })"
    :texto="ti('QUEM.CONECTOU_TEXTO')"
  >
    <button
      v-if="conversas"
      type="button"
      data-nao-e-este
      :disabled="ocupado"
      class="inline-flex items-center self-start gap-1.5 px-1 -ms-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 disabled:opacity-70"
      @click="abrir"
    >
      {{ ti('QUEM.NAO_E') }}
    </button>
  </AvisoDaJornada>

  <Dialog
    ref="janela"
    type="edit"
    width="lg"
    mobile-margin
    :close-on-outside-click="passo !== 'desfazendo'"
    :disable-close="passo === 'desfazendo'"
    :title="
      passo === 'tem-conversas'
        ? ti('TROCA.TEM_CONVERSAS', { perfil })
        : ti('TROCA.TITULO')
    "
    :show-cancel-button="false"
    :show-confirm-button="false"
  >
    <div data-trocar-perfil :data-passo="passo" class="flex flex-col gap-4">
      <template v-if="passo === 'tem-conversas'">
        <p class="m-0 text-base leading-relaxed text-n-slate-12">
          {{ ti('TROCA.TEM_CONVERSAS_TEXTO') }}
        </p>
        <div class="flex flex-col gap-2 sm:flex-row sm:flex-wrap">
          <PedirAjudaAEquipe
            :prefixo="ajuda"
            motivo="PERFIL_ERRADO"
            :caixa="caixa"
            principal
          />
          <BotaoDaJornada
            data-fechar
            secundario
            :rotulo="ti('TROCA.FECHAR')"
            @click="fechar"
          />
        </div>
      </template>
      <template v-else>
        <p
          v-if="passo !== 'nao-desfez'"
          class="m-0 text-base leading-relaxed text-n-slate-12"
        >
          {{ ti('TROCA.TEXTO', { perfil }) }}
        </p>
        <I18nT
          v-if="passo !== 'nao-desfez' && canal.chave === 'instagram'"
          :keypath="`${canal.textos}.TROCA.DICA`"
          tag="p"
          class="m-0 text-base leading-relaxed text-n-slate-12"
        >
          <template #perfil>{{ perfil }}</template>
          <template #trocar>
            <strong class="font-semibold">{{ ti('TROCA.TROCAR') }}</strong>
          </template>
        </I18nT>
        <AvisoDaJornada
          v-if="passo === 'nao-desfez'"
          data-nao-desfez
          alerta
          :titulo="ti('TROCA.NAO_DESFEZ')"
          :texto="ti('TROCA.NAO_DESFEZ_TEXTO', { perfil })"
        />
        <div class="flex flex-col gap-2 sm:flex-row sm:flex-wrap">
          <BotaoDaJornada
            data-desfazer
            :icone="canal.chave === 'instagram' ? canal.icone : ''"
            :carregando="passo === 'desfazendo'"
            :rotulo="
              passo === 'desfazendo'
                ? ti('TROCA.DESFAZENDO')
                : passo === 'nao-desfez'
                  ? ti('TROCA.TENTAR')
                  : ti('TROCA.BOTAO')
            "
            @click="desfazer"
          />
          <PedirAjudaAEquipe
            v-if="passo === 'nao-desfez'"
            :prefixo="ajuda"
            motivo="NAO_DESFEZ"
            :caixa="caixa"
            discreto
          />
          <!-- Sem o X na janela: "Ficar com este" é a saída também depois do erro. -->
          <BotaoDaJornada
            v-if="passo !== 'desfazendo'"
            data-ficar
            secundario
            :rotulo="ti('TROCA.FICAR')"
            @click="fechar"
          />
        </div>
      </template>
    </div>
  </Dialog>
</template>
