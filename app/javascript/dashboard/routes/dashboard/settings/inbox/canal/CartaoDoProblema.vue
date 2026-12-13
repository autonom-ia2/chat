<script setup>
// #3669 — o cartão branco do topo do canal quando há problema: o que aconteceu (a mesma frase do cartão da lista) e um
// passo só. Em conserto é nosso: âmbar, sem botão. Quem não pode resolver lê a quem pedir.
// Os avisos que só a tela do canal conhece (qualidade da Meta, nome em análise, chat do site, Bandwidth) chegam prontos em
// `aviso`: o cartão vem com o tom, a frase e, quando há o que fazer, um passo só. O acesso recusado pela Meta também
// chega por aqui, em vermelho, com o login do Facebook (`acao: 'entrar'`) e a linha de erro quando ele não dá certo.
// #3776: saiu do TopoDoCanal para aparecer igual no topo grande (Visão geral) e no topo enxuto das outras partes.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useConsertoDoCanal } from '../canais/useConsertoDoCanal';
import PedirAjudaAEquipe from '../canais/conectar/PedirAjudaAEquipe.vue';
import EscreverParaQuemMuda from './EscreverParaQuemMuda.vue';
import { ESTADOS, tipoDoCanal } from '../canais/estadoDoCanal';

const props = defineProps({
  caixa: { type: Object, required: true },
  estado: { type: String, required: true },
  podeConectar: { type: Boolean, default: false },
  podeEntrar: { type: Boolean, default: false },
  agora: { type: Number, required: true },
  // O login da plataforma está abrindo: o botão espera e diz isso.
  abrindo: { type: Boolean, default: false },
  // Motivo da última falha do login: '' | 'cancelou' | 'conta' | 'recusou' | 'outro'.
  erroDoLogin: { type: String, default: '' },
  // Falhas seguidas do login: da segunda em diante, "tentar de novo" vira o caminho da Ajuda.
  falhasDoLogin: { type: Number, default: 0 },
  // "Ana Souza ou Bruno Lima": a quem pedir, para quem não pode resolver.
  quemResolve: { type: String, default: '' },
  // #3850: o pedido pronto por e-mail a quem muda ({ nome, endereco }). Vem logo abaixo de "fale com X": o nome aparece
  // uma vez só, e o passo de quem não pode resolver fica no próprio cartão.
  pedido: { type: Object, default: null },
  // { tom: 'ambar' | 'azul' | 'vermelho', icone, titulo, texto, rotulo?, acao?, semPermissao?, esperando?, secundario? }
  aviso: { type: Object, default: null },
  // A saúde da conta não abriu duas vezes seguidas: o cartão diz onde pedir ajuda.
  ajuda: { type: Boolean, default: false },
  // Fora do topo escuro (topo enxuto das partes), o cartão leva a borda para não sumir no fundo claro.
  solto: { type: Boolean, default: false },
});

const emit = defineEmits(['resolver', 'aviso']);

const { t } = useI18n();
// O aviso que abre o login da plataforma: espera enquanto abre e diz quando não deu certo.
const avisoEntra = computed(() => props.aviso?.acao === 'entrar');
// Entrar e registrar esperam a resposta no próprio botão; o link abre outra aba.
const avisoEspera = computed(() =>
  ['entrar', 'registrar'].includes(props.aviso?.acao)
);
const avisoAbreFora = computed(() => props.aviso?.acao === 'link');
// Quando tentar de novo não resolveu, o cartão traz o pedido ao suporte, já com os dados do canal (1 toque, sem menu).
const suporte = computed(() => {
  if (props.aviso?.suporte) return props.aviso.suporte;
  if (props.erroDoLogin === 'outro' && props.falhasDoLogin > 1) return 'LOGIN';
  if (props.ajuda) return 'SAUDE';
  return '';
});

const emConserto = computed(() => props.estado === ESTADOS.EM_CONSERTO);
// Atenção, não queda: a saúde da conta mostra um problema ou não abriu agora (#3669, A1). Âmbar, como o selo.
const atencao = computed(() =>
  [ESTADOS.VER_SAUDE, ESTADOS.SAUDE_SEM_RESPOSTA].includes(props.estado)
);

const { frase, acao, temPermissao, conserto } = useConsertoDoCanal(() => props);

const TOM_DO_ICONE = {
  ambar: 'bg-n-amber-3 text-n-amber-11',
  azul: 'bg-n-blue-3 text-n-blue-11',
  vermelho: 'bg-n-ruby-3 text-n-ruby-11',
};
// #3776: fora do topo escuro, a borda do cartão leva o tom (como a borda do canal com problema na lista).
const TOM_DA_BORDA = {
  ambar: 'ring-n-amber-7',
  azul: 'ring-n-blue-7',
  vermelho: 'ring-n-ruby-7',
};
const tom = computed(() => {
  if (props.aviso) return props.aviso.tom;
  return emConserto.value || atencao.value ? 'ambar' : 'vermelho';
});
const tomDoIcone = computed(() => TOM_DO_ICONE[tom.value]);
const moldura = computed(() =>
  props.solto
    ? ['ring-1 ring-inset', TOM_DA_BORDA[tom.value]]
    : 'dark:bg-n-solid-3'
);
const icone = computed(() => {
  if (props.aviso) return props.aviso.icone;
  if (emConserto.value) return 'i-lucide-wrench';
  return atencao.value ? 'i-lucide-triangle-alert' : 'i-lucide-circle-alert';
});

// O WhatsApp oficial entra de novo pelo Facebook de quem cuida dele: o cartão diz com qual conta.
const pedeLogin = computed(() => props.estado === ESTADOS.PEDE_LOGIN);
const loginDoWhatsapp = computed(
  () => pedeLogin.value && tipoDoCanal(props.caixa) === 'WHATSAPP_OFICIAL'
);
const rotuloDoBotao = computed(() => {
  if (props.abrindo)
    return props.estado === ESTADOS.SAUDE_SEM_RESPOSTA
      ? t('CANAIS_DE_ATENDIMENTO.CARTAO.CONFERINDO')
      : t('CANAIS_DE_ATENDIMENTO.CANAL.ABRINDO');
  if (pedeLogin.value && ['conta', 'recusou'].includes(props.erroDoLogin))
    return t('CANAIS_DE_ATENDIMENTO.CANAL.LOGIN.DE_NOVO');
  return conserto.value?.rotulo || '';
});
// Fechar a janela não é "conta errada": cada motivo diz o que houve e o que fazer.
const ERRO_DO_LOGIN = { cancelou: 'CANCELOU', conta: 'ERRO', outro: 'OUTRO' };
const textoDoErro = computed(() => {
  // O servidor recusou a conta escolhida: a frase diz com qual conta entrar e a quem pedir (#3669, C1).
  if (props.erroDoLogin === 'recusou')
    return t('CANAIS_DE_ATENDIMENTO.CANAL.ENTRAR_DE_NOVO_RECUSADO');
  if (props.erroDoLogin === 'outro' && props.falhasDoLogin > 1)
    return t('CANAIS_DE_ATENDIMENTO.CANAL.LOGIN.OUTRO_DE_NOVO');
  return t(
    `CANAIS_DE_ATENDIMENTO.CANAL.LOGIN.${ERRO_DO_LOGIN[props.erroDoLogin] || 'OUTRO'}`
  );
});
const semPermissao = computed(() =>
  props.quemResolve
    ? t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_RESOLVE', {
        nomes: props.quemResolve,
      })
    : t('CANAIS_DE_ATENDIMENTO.CARTAO.SEM_PERMISSAO')
);
</script>

<template>
  <div
    role="status"
    class="flex items-start gap-4 p-5 shadow-sm rounded-2xl bg-n-solid-1 text-n-slate-12 md:p-6"
    :class="moldura"
    data-problema
    :data-aviso="aviso ? estado : undefined"
  >
    <span
      class="grid shrink-0 rounded-xl size-9 place-items-center sm:size-10"
      :class="tomDoIcone"
      aria-hidden="true"
    >
      <span class="size-5" :class="icone" />
    </span>
    <div v-if="aviso" class="flex flex-col flex-1 min-w-0 gap-3">
      <div class="flex flex-col gap-1">
        <p class="m-0 text-base font-semibold" data-frase>
          {{ aviso.titulo }}
        </p>
        <p class="m-0 text-sm text-n-slate-11">{{ aviso.texto }}</p>
        <p
          v-if="aviso.semPermissao"
          class="m-0 text-sm text-n-slate-11"
          data-sem-permissao
        >
          {{ semPermissao }}
        </p>
        <EscreverParaQuemMuda
          v-if="aviso.semPermissao && pedido"
          class="text-sm"
          :pedido="pedido"
        />
      </div>
      <p
        v-if="aviso.erro"
        role="alert"
        class="flex items-start gap-2 m-0 text-sm text-n-ruby-11"
        data-erro-do-aviso
      >
        <span
          class="i-lucide-circle-x size-4 shrink-0 mt-0.5"
          aria-hidden="true"
        />
        {{ aviso.erro }}
      </p>
      <p
        v-if="avisoEntra && erroDoLogin"
        role="alert"
        class="flex items-start gap-2 m-0 text-sm text-n-ruby-11"
        data-erro-do-login
      >
        <span
          class="i-lucide-circle-x size-4 shrink-0 mt-0.5"
          aria-hidden="true"
        />
        {{ textoDoErro }}
      </p>
      <button
        v-if="aviso.rotulo"
        type="button"
        data-acao-do-aviso
        class="inline-flex items-center self-start justify-center gap-2 px-5 text-sm font-semibold transition min-h-11 rounded-xl disabled:opacity-70 disabled:cursor-wait focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        :class="
          aviso.secundario
            ? 'bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2'
            : 'text-white bg-n-blue-9 hover:bg-n-blue-10'
        "
        :disabled="avisoEspera && abrindo"
        :aria-busy="avisoEspera && abrindo"
        @click="emit('aviso')"
      >
        <span
          v-if="avisoEspera && abrindo"
          class="i-lucide-loader-circle size-4 animate-spin motion-reduce:animate-none"
          aria-hidden="true"
        />
        {{
          avisoEspera && abrindo
            ? aviso.esperando || $t('CANAIS_DE_ATENDIMENTO.CANAL.ABRINDO')
            : aviso.rotulo
        }}
        <template v-if="avisoAbreFora">
          <span class="i-lucide-external-link size-4" aria-hidden="true" />
          <span class="sr-only">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.ABRE_EM_OUTRA_ABA') }}
          </span>
        </template>
      </button>
      <PedirAjudaAEquipe
        v-if="suporte"
        discreto
        prefixo="CANAIS_DE_ATENDIMENTO.CANAL.SUPORTE"
        :motivo="suporte"
        :caixa="caixa"
        :numero="caixa.phone_number || ''"
      />
    </div>
    <div v-else class="flex flex-col flex-1 min-w-0 gap-3">
      <div class="flex flex-col gap-1">
        <p class="m-0 text-base font-semibold" data-frase>{{ frase }}</p>
        <p
          v-if="loginDoWhatsapp && temPermissao && !erroDoLogin"
          class="m-0 text-sm text-n-slate-11"
          data-apoio-do-login
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.LOGIN.APOIO_WHATSAPP') }}
        </p>
        <p
          v-if="acao && !temPermissao"
          class="m-0 text-sm text-n-slate-11"
          data-sem-permissao
        >
          {{ semPermissao }}
        </p>
        <EscreverParaQuemMuda
          v-if="acao && !temPermissao && pedido"
          class="text-sm"
          :pedido="pedido"
        />
      </div>
      <p
        v-if="pedeLogin && erroDoLogin"
        role="alert"
        class="flex items-start gap-2 m-0 text-sm text-n-ruby-11"
        data-erro-do-login
      >
        <span
          class="i-lucide-circle-x size-4 shrink-0 mt-0.5"
          aria-hidden="true"
        />
        {{ textoDoErro }}
      </p>
      <button
        v-if="conserto"
        type="button"
        data-resolver
        class="inline-flex items-center self-start justify-center gap-2 px-5 text-sm font-semibold text-white transition min-h-11 rounded-xl bg-n-blue-9 hover:bg-n-blue-10 disabled:opacity-70 disabled:cursor-wait focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        :disabled="abrindo"
        :aria-busy="abrindo"
        @click="emit('resolver', conserto.destino)"
      >
        <span
          v-if="abrindo"
          class="i-lucide-loader-circle size-4 animate-spin"
          aria-hidden="true"
        />
        {{ rotuloDoBotao }}
      </button>
      <p v-if="ajuda" class="m-0 text-sm text-n-slate-11" data-ajuda>
        {{ $t('CANAIS_DE_ATENDIMENTO.CARTAO.SAUDE_AJUDA') }}
      </p>
      <PedirAjudaAEquipe
        v-if="suporte"
        discreto
        prefixo="CANAIS_DE_ATENDIMENTO.CANAL.SUPORTE"
        :motivo="suporte"
        :caixa="caixa"
        :numero="caixa.phone_number || ''"
      />
    </div>
  </div>
</template>
