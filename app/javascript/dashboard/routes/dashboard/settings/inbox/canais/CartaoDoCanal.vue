<script setup>
// #3614 — um canal na grade, no desenho dos cartões de Agentes. O cartão inteiro abre o canal: o link cobre o cartão por
// baixo (sem botão dentro dele), e o "⋯" e o botão de conserto ficam por cima, fora do link. Canal com problema diz o
// que aconteceu e traz o passo para resolver; em conserto é nosso: âmbar, sem botão.
// O cartão é uma subgrade da grade de fora (grid-rows-subgrid), em três faixas: quem é o canal; o que aconteceu e o botão
// que resolve; o selo. Assim o texto, o botão e o selo caem na mesma altura em todos os cartões da fileira, mesmo
// quando um tem o número e o outro não, ou quando uma frase quebra em mais linhas.
// A coluna do cartão é grid-cols-1 (minmax(0, 1fr)): sem ela a coluna seria "auto" e cresceria até o nome inteiro, que
// não quebra, empurrando o "⋯" e a seta para fora do cartão. Com ela o nome encurta com reticências.
// Teclado do menu no padrão WAI-ARIA: Enter/Espaço/↓ abrem e focam o primeiro item, ↑/↓ andam, Esc fecha e volta o foco.
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { OnClickOutside } from '@vueuse/components';
import LogoDoCanal from './LogoDoCanal.vue';
import NumeroComBandeira from './NumeroComBandeira.vue';
import { useConsertoDoCanal } from './useConsertoDoCanal';
import { ESTADOS, SELOS, nomeEEndereco, tipoDoCanal } from './estadoDoCanal';
import { telefoneComBandeira } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';

const props = defineProps({
  caixa: { type: Object, required: true },
  estado: { type: String, required: true },
  podeApagar: { type: Boolean, default: false },
  // Reconectar o WhatsApp do celular: quem gerencia os canais (administrador ou inbox_manage).
  podeConectar: { type: Boolean, default: false },
  // Entrar de novo na conta do Instagram, Facebook, e-mail: quem gerencia integrações (integration_manage).
  podeEntrar: { type: Boolean, default: false },
  agora: { type: Number, required: true },
  // Quem não resolve nenhum aviso lê a quem pedir uma vez só, no topo da página: o cartão não repete.
  avisoNoCartao: { type: Boolean, default: true },
  // O canal que já está no "Comece por aqui" do topo: o cartão não repete o botão.
  emDestaque: { type: Boolean, default: false },
  // #3794: "Ana Souza ou Bruno Lima", os administradores, para quem não pode resolver ler a quem pedir (como no topo da
  // tela do canal). Vazio: o cartão diz para tocar no canal.
  quemResolve: { type: String, default: '' },
});

const emit = defineEmits(['apagar']);

const { t } = useI18n();
const router = useRouter();

const id = computed(() => `canal-${props.caixa.id}`);
const exibicao = computed(() => nomeEEndereco(props.caixa));
const tipo = computed(() =>
  t(`CANAIS_DE_ATENDIMENTO.TIPO.${tipoDoCanal(props.caixa)}`)
);
const selo = computed(() => SELOS[props.estado]);
const comProblema = computed(() => props.estado !== ESTADOS.FUNCIONANDO);
const emConserto = computed(() => props.estado === ESTADOS.EM_CONSERTO);

const { frase, acao, temPermissao, rotulo, conserto, resolver, abrindo } =
  useConsertoDoCanal(() => props);
const resolverAgora = () => resolver(router);
// Canal com problema que a pessoa resolve: tocar no cartão leva ao mesmo lugar do botão (a aba Conexão, por exemplo).
const destinoDoCartao = computed(() =>
  conserto.value
    ? conserto.value.destino
    : { name: 'settings_inbox_show', params: { inboxId: props.caixa.id } }
);
// O telefone vai com a bandeira e sem o DDI; o e-mail quebra depois do @, nunca no meio do nome.
const enderecoEhTelefone = computed(
  () => !!telefoneComBandeira(exibicao.value.endereco).pais
);
const partesDoEndereco = computed(() => {
  const endereco = exibicao.value.endereco || '';
  const arroba = endereco.indexOf('@');
  return arroba < 0
    ? [endereco]
    : [endereco.slice(0, arroba + 1), endereco.slice(arroba + 1)];
});

const aberto = ref(false);
const botaoRef = ref(null);
const menuRef = ref(null);
const itens = () => [
  ...(menuRef.value?.querySelectorAll('[role="menuitem"]') || []),
];
const abrir = async () => {
  aberto.value = true;
  await nextTick();
  itens()[0]?.focus();
};
const fechar = ({ devolverFoco = true } = {}) => {
  if (!aberto.value) return;
  aberto.value = false;
  if (devolverFoco) botaoRef.value?.focus();
};
const alternar = () => (aberto.value ? fechar() : abrir());
const andar = passo => {
  const lista = itens();
  if (!lista.length) return;
  const atual = lista.indexOf(document.activeElement);
  lista[(atual + passo + lista.length) % lista.length].focus();
};
const apagar = () => {
  fechar({ devolverFoco: false });
  // Vai o conserto vivo (não uma cópia): o texto do botão acompanha o idioma, que pode chegar depois do toque.
  emit('apagar', props.caixa, conserto);
};
</script>

<template>
  <li
    class="relative grid grid-cols-1 p-5 transition grid-rows-subgrid row-span-3 gap-y-0 shadow-sm rounded-2xl bg-n-solid-1 ring-1 ring-inset hover:shadow-md focus-within:shadow-md"
    :class="
      comProblema && !emConserto
        ? 'ring-n-ruby-6 hover:ring-n-ruby-8'
        : 'ring-n-weak dark:ring-n-slate-6 hover:ring-n-slate-7'
    "
    :data-canal="caixa.id"
    :data-atencao="comProblema ? estado : undefined"
  >
    <router-link
      data-abrir
      :to="destinoDoCartao"
      :aria-labelledby="`${id}-nome ${id}-tipo ${id}-selo`"
      class="absolute inset-0 rounded-2xl focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
    />

    <div class="flex items-start gap-3 pointer-events-none">
      <LogoDoCanal :caixa="caixa" />
      <div class="flex flex-col flex-1 min-w-0 gap-0.5 pt-0.5">
        <bdi
          :id="`${id}-nome`"
          dir="auto"
          class="text-base font-semibold truncate text-n-slate-12"
          :title="exibicao.nome"
          data-nome
        >
          <NumeroComBandeira :texto="exibicao.nome" />
        </bdi>
        <span
          :id="`${id}-tipo`"
          class="flex flex-col min-w-0 text-sm text-n-slate-11"
        >
          <span class="break-words" data-tipo>{{ tipo }}</span>
          <bdi
            v-if="exibicao.endereco"
            dir="auto"
            class="break-words pointer-events-auto select-text"
            data-endereco
            :title="exibicao.endereco"
          >
            <NumeroComBandeira
              v-if="enderecoEhTelefone"
              :texto="exibicao.endereco"
            />
            <template v-else>
              {{ partesDoEndereco[0] }}<wbr v-if="partesDoEndereco[1]" />{{
                partesDoEndereco[1]
              }}
            </template>
          </bdi>
        </span>
      </div>
      <OnClickOutside
        v-if="podeApagar"
        class="relative pointer-events-auto shrink-0 -me-2 -mt-2"
        :class="aberto ? 'z-40' : 'z-10'"
        @trigger="fechar({ devolverFoco: false })"
      >
        <button
          ref="botaoRef"
          type="button"
          data-mais-opcoes
          aria-haspopup="menu"
          :aria-expanded="aberto"
          :aria-controls="`${id}-menu`"
          :aria-label="
            $t('CANAIS_DE_ATENDIMENTO.LINHA.MAIS_OPCOES', {
              nome: exibicao.nome,
            })
          "
          class="grid rounded-xl size-11 place-items-center text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="alternar"
          @keydown.down.prevent="abrir"
          @keydown.esc="fechar()"
        >
          <span class="i-lucide-ellipsis size-5" aria-hidden="true" />
        </button>
        <div
          v-if="aberto"
          :id="`${id}-menu`"
          ref="menuRef"
          role="menu"
          class="absolute z-30 p-1 mt-1 border shadow-lg end-0 top-full min-w-[12rem] rounded-xl border-n-weak dark:border-n-slate-6 bg-n-solid-1"
          @keydown.esc.prevent="fechar()"
          @keydown.down.prevent="andar(1)"
          @keydown.up.prevent="andar(-1)"
          @keydown.tab="fechar({ devolverFoco: false })"
        >
          <button
            type="button"
            role="menuitem"
            data-apagar
            class="flex items-center w-full gap-3 px-3 text-sm font-medium rounded-lg min-h-11 text-start text-n-ruby-11 hover:bg-n-ruby-2 focus-visible:bg-n-ruby-2 focus-visible:outline-none"
            @click="apagar"
          >
            <span class="i-lucide-trash-2 size-4" aria-hidden="true" />
            {{ $t('CANAIS_DE_ATENDIMENTO.LINHA.APAGAR') }}
          </button>
        </div>
      </OnClickOutside>
    </div>

    <!-- Faixa do meio: sempre presente (a subgrade conta as faixas pela ordem), vazia no canal que funciona. -->
    <div
      class="flex flex-col gap-4 pointer-events-none"
      :class="{ 'pt-4': comProblema }"
      data-meio
    >
      <p v-if="comProblema" class="mb-0 text-sm text-n-slate-12" data-frase>
        {{ frase }}
        <span
          v-if="acao && !temPermissao && avisoNoCartao"
          data-sem-permissao
          class="block mt-1 text-n-slate-11"
        >
          {{
            quemResolve
              ? $t('CANAIS_DE_ATENDIMENTO.CANAL.QUEM_RESOLVE', {
                  nomes: quemResolve,
                })
              : $t('CANAIS_DE_ATENDIMENTO.CARTAO.SEM_PERMISSAO_NA_LISTA')
          }}
        </span>
      </p>

      <button
        v-if="conserto && !emDestaque"
        type="button"
        data-resolver
        :aria-label="
          $t('CANAIS_DE_ATENDIMENTO.CARTAO.ROTULO_DA_ACAO', {
            acao: rotulo,
            nome: exibicao.nome,
          })
        "
        :disabled="abrindo"
        :aria-busy="abrindo"
        class="relative z-10 inline-flex items-center justify-center w-full gap-2 mt-auto px-4 text-sm font-semibold transition pointer-events-auto min-h-11 rounded-xl bg-n-solid-1 text-n-blue-11 ring-1 ring-inset ring-n-blue-7 hover:bg-n-blue-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11 disabled:cursor-wait disabled:opacity-80"
        @click="resolverAgora"
      >
        {{ abrindo ? $t('CANAIS_DE_ATENDIMENTO.CANAL.ABRINDO') : rotulo }}
        <span
          :class="
            abrindo
              ? 'i-lucide-loader-circle animate-spin'
              : 'i-lucide-arrow-right rtl:rotate-180'
          "
          class="size-4"
          aria-hidden="true"
        />
      </button>
    </div>

    <div class="flex items-center gap-2 pt-4 pointer-events-none">
      <span
        :id="`${id}-selo`"
        class="inline-flex items-center gap-1.5 px-2.5 py-0.5 text-xs font-medium rounded-full w-fit text-n-slate-12"
        :class="selo.tom"
        :data-selo="estado"
      >
        <span
          class="rounded-full size-2"
          :class="selo.ponto"
          aria-hidden="true"
        />
        {{ $t(`CANAIS_DE_ATENDIMENTO.SELO.${selo.chave}`) }}
      </span>
      <span class="flex-1" />
      <span
        class="i-lucide-chevron-right size-5 text-n-slate-10 rtl:rotate-180"
        aria-hidden="true"
      />
    </div>
  </li>
</template>
