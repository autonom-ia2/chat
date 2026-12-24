<script setup>
// #3669 — "Pessoas da equipe neste canal": a aba "Agentes" (Usuários) virou uma lista com caixas de marcar, igual ao
// passo Quem atende da jornada Conectar (#3651). Lista salva no botão do cartão (decisão 3A). Ninguém marcado: o botão
// trava e diz por quê (tela 79). Não salvou: o aviso fica no cartão e as marcações continuam (tela 80).
// #3766: sair da parte com a lista mudada e não salva pergunta antes (o mesmo aviso do "No seu site"); fechar a aba
// também, pelo aviso do próprio navegador.
import {
  computed,
  nextTick,
  onMounted,
  onUnmounted,
  ref,
  useId,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { onBeforeRouteLeave, onBeforeRouteUpdate } from 'vue-router';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import { useContaMudou } from 'dashboard/components/autonomia/guide/contaMudou';
import { juntarEscolhidos } from 'dashboard/helper/manterDigitado';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import { usePodeAbrir } from 'dashboard/components-next/sidebar/fork/usePodeAbrir';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import AvisoQuemVeNoCrm from '../../settingsPage/components/AvisoQuemVeNoCrm.vue';
import LinhaQueAbre from './LinhaQueAbre.vue';
import NaoCarregou from './NaoCarregou.vue';
import NaoSalvou from './NaoSalvou.vue';
import { useCarga } from './useCarga';

const props = defineProps({
  inbox: { type: Object, required: true },
  podeMudar: { type: Boolean, default: false },
  // Os dois cartões que leem do servidor falharam juntos: a parte mostra um aviso só, no topo (QuemAtende).
  falhaNoTopo: { type: Boolean, default: false },
  // Sem a escolha do agente de IA, as pessoas são a resposta da parte: a linha já vem aberta.
  abertaDeInicio: { type: Boolean, default: false },
});
const emit = defineEmits(['carga', 'ninguem']);

const { t } = useI18n();
const idDoCartao = useId();
const tp = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.PESSOAS.${chave}`, valores);

const store = useStore();
const equipe = useMapGetter('agents/getAgents');
const eu = useMapGetter('getCurrentUser');
const { podeAbrir } = usePodeAbrir();

// Quem atende hoje (salvo) e o que está marcado na tela.
const salvos = ref([]);
const marcados = ref([]);

const buscar = async () => {
  const [chegou, { data }] = await Promise.all([
    store.dispatch('agents/get'),
    InboxMembersAPI.show(props.inbox.id),
  ]);
  if (!chegou) throw new Error('agents');
  salvos.value = (data.payload || []).map(pessoa => pessoa.id);
  marcados.value = [...salvos.value];
};
const { estado: carga, parada, carregar } = useCarga(buscar);
// Quem atende mudou por fora (o Guia, um colega): a lista de agora entra sem
// desfazer o que a pessoa marcou. Só vale a última leitura pedida.
let leitura = 0;
const reler = async () => {
  if (carga.value !== 'pronta') return;
  leitura += 1;
  const minha = leitura;
  try {
    const { data } = await InboxMembersAPI.show(props.inbox.id);
    if (minha !== leitura) return;
    const agora = (data.payload || []).map(pessoa => pessoa.id);
    marcados.value = juntarEscolhidos(salvos.value, marcados.value, agora);
    salvos.value = agora;
  } catch {
    // Sem resposta, a lista fica como estava.
  }
};
useContaMudou(['inbox_members'], reler);
// Falha que não muda sozinha vai como 'parada': o aviso único do topo não promete tentar de novo.
watch(
  [carga, parada],
  ([estado, semVolta]) =>
    emit('carga', estado === 'falhou' && semVolta ? 'parada' : estado),
  { immediate: true }
);
const raiz = ref(null);
// "Marcar pessoas", no cartão de cima, traz a pessoa até a lista (a linha já está aberta: ninguém marcado a prende).
const mostrar = () => {
  const lugar = raiz.value?.$el;
  lugar?.scrollIntoView({ behavior: 'smooth', block: 'start' });
  lugar
    ?.querySelector('input[type="checkbox"]')
    ?.focus({ preventScroll: true });
};
defineExpose({ carregar, mostrar });

const STATUS = ['online', 'busy', 'offline'];
const pessoas = computed(() =>
  [...equipe.value]
    .sort((a, b) => (a.name || '').localeCompare(b.name || ''))
    .map(pessoa => ({
      id: pessoa.id,
      nome: pessoa.name,
      foto: pessoa.thumbnail || pessoa.avatar_url || '',
      nomeDaFoto: pessoa.name,
      // "você" vai na linha do papel: no celular o nome não quebra em três linhas.
      papel: [
        pessoa.role === 'administrator'
          ? tp('PAPEL.ADMIN')
          : tp('PAPEL.ATENDENTE'),
        pessoa.id === eu.value?.id ? tp('VOCE') : '',
      ]
        .filter(Boolean)
        .join(' · '),
      status: STATUS.includes(pessoa.availability_status)
        ? pessoa.availability_status
        : 'offline',
    }))
);

const todas = computed(
  () =>
    pessoas.value.length > 0 &&
    pessoas.value.every(pessoa => marcados.value.includes(pessoa.id))
);
const algumas = computed(() => marcados.value.length > 0 && !todas.value);
const ninguem = computed(
  () => carga.value === 'pronta' && marcados.value.length === 0
);
const mudou = computed(
  () =>
    marcados.value.length !== salvos.value.length ||
    marcados.value.some(id => !salvos.value.includes(id))
);

const salvando = ref(false);
const naoSalvou = ref(false);
const salvou = ref(false);

const alternar = id => {
  salvou.value = false;
  marcados.value = marcados.value.includes(id)
    ? marcados.value.filter(marcado => marcado !== id)
    : [...marcados.value, id];
};
// Mexeu e quer desfazer: volta a lista ao que está salvo, sem marcar de novo uma por uma.
const voltarComoEstava = () => {
  if (salvando.value) return;
  salvou.value = false;
  marcados.value = [...salvos.value];
};
const alternarTodas = () => {
  salvou.value = false;
  marcados.value = todas.value ? [] : pessoas.value.map(pessoa => pessoa.id);
};

const enviar = async () => {
  salvando.value = true;
  naoSalvou.value = false;
  try {
    // A lista vai inteira ao servidor: sai da de agora, para não devolver nem
    // tirar o acesso de quem mudou enquanto a tela estava aberta.
    await reler();
    if (ninguem.value) return false;
    const lista = [...marcados.value];
    await InboxMembersAPI.update({ inboxId: props.inbox.id, agentList: lista });
    leitura += 1;
    salvos.value = lista;
    salvou.value = true;
    return true;
  } catch {
    naoSalvou.value = true;
    return false;
  } finally {
    salvando.value = false;
  }
};
// Responde se salvou. Um salvamento já a caminho (o botão tocado antes de sair) é o mesmo: quem pede espera por ele.
let salvamento = Promise.resolve(false);
const salvar = () => {
  if (salvando.value) return salvamento;
  if (ninguem.value) return Promise.resolve(false);
  salvamento = enviar();
  return salvamento;
};

// Quem está numa lista, em poucas palavras ("Ana Souza e Bruno Lima"); vazio quando não há ninguém.
const descrever = ids => {
  const nomes = pessoas.value
    .filter(pessoa => ids.includes(pessoa.id))
    .map(pessoa => pessoa.nome);
  if (!nomes.length) return '';
  if (nomes.length === 1) return nomes[0];
  if (nomes.length === 2)
    return tp('RESUMO.DOIS', { a: nomes[0], b: nomes[1] });
  if (nomes.length === pessoas.value.length)
    return tp('RESUMO.TODAS', { n: nomes.length });
  return tp('RESUMO.MAIS', {
    nomes: nomes.slice(0, 2).join(', '),
    n: nomes.length - 2,
  });
};
// O resumo da linha fechada: quem está marcado, em poucas palavras.
const resumo = computed(() => {
  if (carga.value === 'falhou') {
    return props.falhaNoTopo ? '' : tp('NAO_CARREGOU');
  }
  if (carga.value !== 'pronta') return tp('CARREGANDO');
  const quem = descrever(marcados.value) || tp('RESUMO.NINGUEM');
  // Marcado na tela e ainda não salvo: o resumo não pode parecer valendo.
  return mudou.value ? tp('RESUMO.NAO_SALVO', { quem }) : quem;
});
// O aviso do topo diz o que vale de verdade: ninguém salvo. Só desmarcar na tela fica aqui (resumo e motivo no Salvar).
const ninguemSalvo = computed(
  () => carga.value === 'pronta' && salvos.value.length === 0
);
watch(ninguemSalvo, valor => emit('ninguem', valor), { immediate: true });
// Algo pede atenção: a linha não fecha.
const presa = computed(
  () =>
    (carga.value === 'falhou' && !props.falhaNoTopo) ||
    naoSalvou.value ||
    ninguem.value ||
    (carga.value === 'pronta' && mudou.value)
);

// Sair (outra parte, outra tela, voltar) com a lista mudada e não salva: o aviso pergunta, para nada se perder calado.
// Fechar o aviso (Esc, tocar fora, "Continuar aqui") é ficar.
const pendente = computed(() => props.podeMudar && mudou.value);
const avisoDeSair = ref(null);
const salvandoAoSair = ref(false);
let decidir = null;
const perguntarAntesDeSair = () => {
  if (!pendente.value) return true;
  // Um aviso que ficou pendurado (o voltar do navegador com ele aberto) não segura nem autoriza este: ele fica.
  decidir?.(false);
  avisoDeSair.value?.open();
  return new Promise(resolve => {
    decidir = resolve;
  });
};
onBeforeRouteLeave(perguntarAntesDeSair);
// Mesma parte do mesmo canal (só a consulta mudou) não pergunta; outra parte ou outro canal, sim.
onBeforeRouteUpdate((para, de) =>
  para.path === de.path ? true : perguntarAntesDeSair()
);
const responder = sair => {
  const resolve = decidir;
  decidir = null;
  avisoDeSair.value?.close();
  resolve?.(sair);
};
const aoFecharOAviso = () => {
  if (decidir) responder(false);
};
const salvarESair = async () => {
  // O salvamento responde só ao aviso que o pediu: fechado e aberto de novo, não decide pelo aviso novo.
  const aviso = decidir;
  salvandoAoSair.value = true;
  // Um salvamento a caminho pode ser de uma lista anterior (a pessoa mexeu enquanto ele ia): salva o que está na tela.
  let salvouTudo = await salvar();
  // Só se a pessoa ainda espera neste aviso: depois de "Sair sem salvar" (ou de fechar), nada mais é gravado.
  if (salvouTudo && mudou.value && decidir === aviso)
    salvouTudo = await salvar();
  salvouTudo = salvouTudo && !mudou.value;
  salvandoAoSair.value = false;
  if (decidir !== aviso) return;
  responder(salvouTudo);
  if (salvouTudo) return;
  // Não salvou: fica na parte, e o aviso com o "Tentar de novo" vem para a vista.
  await nextTick();
  const erro = raiz.value?.$el?.querySelector('[data-nao-salvou]');
  erro?.scrollIntoView({ block: 'center' });
  erro?.querySelector('[data-tentar-de-novo]')?.focus();
};
// Ninguém marcado não salva: em vez de "Salvar e sair", o aviso leva de volta à lista para marcar alguém.
const marcarAlguem = async () => {
  responder(false);
  await nextTick();
  mostrar();
};
const tituloDoAviso = computed(() =>
  ninguem.value ? tp('SAIR.TITULO_NINGUEM') : tp('SAIR.TITULO')
);
// Com ninguém marcado, o aviso diz por que não há "Salvar e sair" (só se chega aqui com alguém salvo).
const apoioDoAviso = computed(() => {
  const quem = descrever(salvos.value);
  if (ninguem.value) return tp('SAIR.APOIO_NINGUEM', { quem });
  return quem ? tp('SAIR.APOIO', { quem }) : tp('SAIR.APOIO_VAZIO');
});
// Não salvou: o aviso diz o que continua valendo de verdade, além de que as marcações seguem na tela.
const textoDoNaoSalvou = computed(() => {
  const quem = descrever(salvos.value);
  return quem ? tp('NAO_SALVOU.TEXTO', { quem }) : tp('NAO_SALVOU.TEXTO_VAZIO');
});
// Fechar a aba ou recarregar: só o aviso do próprio navegador é possível, e só com algo por salvar.
const avisarAoFechar = evento => {
  if (!pendente.value) return;
  evento.preventDefault();
  evento.returnValue = '';
};
onMounted(() => window.addEventListener('beforeunload', avisarAoFechar));
onUnmounted(() => {
  window.removeEventListener('beforeunload', avisarAoFechar);
  responder(false);
});

const rotaDeConvidar = { name: 'agent_list' };
const podeConvidar = computed(
  () => props.podeMudar && podeAbrir(rotaDeConvidar)
);

const SELO = {
  online: 'bg-n-teal-3 text-n-teal-11',
  busy: 'bg-n-amber-3 text-n-amber-11',
  offline: 'bg-n-slate-3 text-n-slate-11',
};
</script>

<template>
  <LinhaQueAbre
    ref="raiz"
    data-pessoas-do-canal
    :titulo="tp('TITULO')"
    :resumo="resumo"
    :aberta-de-inicio="abertaDeInicio"
    :presa="presa"
    :alerta="ninguem"
  >
    <p class="m-0 text-sm text-n-slate-11">{{ tp('APOIO') }}</p>
    <template v-if="carga === 'carregando' && !salvos.length">
      <p role="status" class="m-0 text-sm text-n-slate-11">
        {{ tp('CARREGANDO') }}
      </p>
      <div
        data-esqueleto
        aria-hidden="true"
        class="flex flex-col gap-px overflow-hidden rounded-xl ring-1 ring-inset ring-n-weak"
      >
        <span
          v-for="n in 3"
          :key="n"
          class="flex items-center gap-3 px-4 h-16 bg-n-solid-1"
        >
          <span
            class="rounded-full size-10 bg-n-slate-3 motion-safe:animate-pulse"
          />
          <span
            class="w-1/3 h-4 rounded-lg bg-n-slate-3 motion-safe:animate-pulse"
          />
        </span>
      </div>
    </template>

    <NaoCarregou
      v-else-if="carga === 'falhou' && !falhaNoTopo"
      :titulo="tp('NAO_CARREGOU')"
      :caixa="inbox"
      :parada="parada"
      motivo="EQUIPE_NAO_CARREGOU"
      @carregar="carregar"
    />

    <p v-else-if="carga === 'falhou'" class="sr-only">
      {{ tp('NAO_CARREGOU') }}
    </p>

    <template v-else>
      <NaoSalvou
        v-if="naoSalvou"
        :caixa="inbox"
        :salvando="salvando"
        :texto="textoDoNaoSalvou"
        @tentar="salvar"
      />

      <ul
        data-pessoas
        class="flex flex-col p-0 m-0 overflow-hidden list-none divide-y rounded-xl ring-1 ring-inset ring-n-weak dark:ring-n-slate-6 divide-n-weak"
      >
        <li v-if="pessoas.length > 1" class="bg-n-alpha-1">
          <label
            data-todas
            class="flex items-center gap-4 px-4 min-h-14 has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:-outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
            :class="podeMudar ? 'cursor-pointer' : ''"
          >
            <Checkbox
              :model-value="todas"
              :indeterminate="algumas"
              :disabled="!podeMudar"
              grande
              @update:model-value="alternarTodas"
            />
            <span class="text-base font-semibold text-n-slate-12">
              {{ tp('TODAS') }}
            </span>
          </label>
        </li>
        <li v-for="pessoa in pessoas" :key="pessoa.id">
          <label
            :data-pessoa="pessoa.id"
            class="flex items-center gap-3 px-4 py-2 sm:gap-4 min-h-16 has-[:focus-visible]:outline has-[:focus-visible]:outline-2 has-[:focus-visible]:-outline-offset-2 has-[:focus-visible]:outline-n-blue-11"
            :class="podeMudar ? 'cursor-pointer hover:bg-n-alpha-1' : ''"
          >
            <Checkbox
              :model-value="marcados.includes(pessoa.id)"
              :disabled="!podeMudar"
              grande
              @update:model-value="alternar(pessoa.id)"
            />
            <Avatar
              :name="pessoa.nomeDaFoto"
              :src="pessoa.foto"
              :size="36"
              :status="pessoa.status"
              rounded-full
            />
            <span class="flex flex-col flex-1 min-w-0">
              <span class="text-base break-words text-n-slate-12">
                {{ pessoa.nome }}
              </span>
              <span class="text-sm text-n-slate-11 whitespace-nowrap">
                {{ pessoa.papel }}
              </span>
            </span>
            <span
              :data-status="pessoa.status"
              class="sr-only px-2 py-0.5 text-xs font-semibold rounded-full shrink-0 sm:not-sr-only sm:inline-flex"
              :class="SELO[pessoa.status]"
            >
              {{ tp(`STATUS.${pessoa.status.toUpperCase()}`) }}
            </span>
          </label>
        </li>
      </ul>

      <div
        v-if="podeMudar"
        class="flex flex-col gap-3 sm:flex-row sm:flex-wrap sm:items-center"
      >
        <!-- Não salvou: a ação é o "Tentar de novo" do aviso; dois botões azuis para a mesma coisa confundem. -->
        <!-- Só aparece quando há o que salvar: aceso sem mudança, parece faltar um passo. -->
        <BotaoDaJornada
          v-if="!naoSalvou && (mudou || ninguem)"
          data-salvar-pessoas
          :carregando="salvando"
          :aria-disabled="ninguem || undefined"
          :aria-describedby="ninguem ? `${idDoCartao}-ninguem` : undefined"
          :class="ninguem ? 'opacity-50 cursor-not-allowed' : ''"
          :rotulo="tp('SALVAR')"
          @click="salvar"
        />
        <p
          v-if="ninguem"
          :id="`${idDoCartao}-ninguem`"
          data-ninguem-motivo
          class="m-0 text-sm text-n-slate-11"
        >
          {{ tp('NINGUEM_MOTIVO') }}
        </p>
        <p
          v-if="salvou && !mudou"
          role="status"
          data-pessoas-salvas
          class="inline-flex items-center gap-1.5 m-0 text-sm font-medium text-n-teal-11"
        >
          <span class="i-lucide-check size-4" aria-hidden="true" />
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_ATENDE.SALVO') }}
        </p>
        <p
          v-else-if="mudou && !ninguem && !naoSalvou"
          data-falta-salvar
          class="m-0 text-sm text-n-slate-11"
        >
          {{ tp('FALTA_SALVAR') }}
        </p>
        <button
          v-if="mudou && salvos.length && !naoSalvou && !salvando"
          type="button"
          data-voltar-como-estava
          class="inline-flex items-center px-1 -ms-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="voltarComoEstava"
        >
          {{ tp('VOLTAR') }}
        </button>
        <router-link
          v-if="podeConvidar"
          :to="rotaDeConvidar"
          data-convidar
          class="inline-flex items-center px-1 -ms-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        >
          {{ tp('CONVIDAR') }}
        </router-link>
      </div>
      <AvisoQuemVeNoCrm
        do-canal
        :inbox-id="inbox.id"
        class="empty:hidden [&>aside]:mb-0"
      />
    </template>
    <Dialog
      v-if="podeMudar"
      ref="avisoDeSair"
      type="alert"
      width="md"
      mobile-margin
      :title="tituloDoAviso"
      :description="apoioDoAviso"
      @close="aoFecharOAviso"
    >
      <template #footer>
        <div
          class="flex flex-col w-full gap-2 [&>*]:w-full [&>*]:justify-center"
        >
          <BotaoDaJornada
            v-if="ninguem"
            :rotulo="tp('SAIR.MARCAR')"
            data-marcar-alguem
            @click="marcarAlguem"
          />
          <BotaoDaJornada
            v-else
            :rotulo="tp('SAIR.SALVAR')"
            :carregando="salvandoAoSair"
            data-salvar-e-sair
            @click="salvarESair"
          />
          <BotaoDaJornada
            secundario
            :rotulo="tp('SAIR.DESCARTAR')"
            data-sair-sem-salvar
            @click="responder(true)"
          />
          <BotaoDaJornada
            v-if="!ninguem"
            secundario
            :rotulo="tp('SAIR.FICAR')"
            data-continuar-aqui
            @click="responder(false)"
          />
        </div>
      </template>
    </Dialog>
  </LinhaQueAbre>
</template>
