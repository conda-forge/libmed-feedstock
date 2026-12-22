! Parallel MED through the Fortran API (medfwrap), on 2 ranks.
!
! Same as test_par.c: both ranks write their own block into one file opened with
! mpfope. Each rank then reads the block of the other rank in parallel, and rank 0
! reads everything sequentially with mfiope. Every value is checked.
program test_par
  implicit none
  include 'mpif.h'
  include 'med.hf90'

  integer, parameter :: nnodes = 1001, sdim = 3, ncomp = 2
  character(len=*), parameter :: fname = 'test_par_f.med'
  character(len=64) :: mesh, field
  character(len=16) :: axes(sdim), axunits(sdim), comps(ncomp), units(ncomp)
  real*8 :: coo(sdim*nnodes), val(ncomp*nnodes)
  integer*8 :: fid
  integer :: rank, nprocs, first, count, ierr, cret, i, j

  call MPI_INIT(ierr)
  call check(ierr, 'MPI_INIT')
  call MPI_COMM_RANK(MPI_COMM_WORLD, rank, ierr)
  call MPI_COMM_SIZE(MPI_COMM_WORLD, nprocs, ierr)
  if (nprocs /= 2) call check(-1, 'the test needs exactly 2 ranks')

  mesh = 'mesh'
  field = 'field'
  axes = (/ 'x', 'y', 'z' /)
  axunits = 'm'
  comps = (/ 'a', 'b' /)
  units = 'm'

  ! Write: one file, one block per rank
  call mpfope(fid, fname, MED_ACC_CREAT, MPI_COMM_WORLD, MPI_INFO_NULL, cret)
  call check(cret, 'mpfope (create)')
  call mmhcre(fid, mesh, sdim, sdim, MED_UNSTRUCTURED_MESH, 'parallel test', 's', &
              MED_SORT_DTIT, MED_CARTESIAN, axes, axunits, cret)
  call check(cret, 'mmhcre')
  call mfdcre(fid, field, MED_FLOAT64, ncomp, comps, units, 's', mesh, cret)
  call check(cret, 'mfdcre')

  call block_of(rank, first, count)
  do i = 1, count
    do j = 1, sdim
      coo((i-1)*sdim + j) = coo_value(first + i - 1, j)
    end do
    do j = 1, ncomp
      val((i-1)*ncomp + j) = field_value(first + i - 1, j)
    end do
  end do
  call transfer_block(rank, .true.)
  call mficlo(fid, cret)
  call check(cret, 'mficlo')
  call MPI_BARRIER(MPI_COMM_WORLD, ierr)

  ! Read in parallel the block written by the other rank
  coo = -1.d0
  val = 1.d0
  call mpfope(fid, fname, MED_ACC_RDONLY, MPI_COMM_WORLD, MPI_INFO_NULL, cret)
  call check(cret, 'mpfope (read)')
  call transfer_block(1 - rank, .false.)
  call block_of(1 - rank, first, count)
  call check_values(first, count)
  call mficlo(fid, cret)
  call check(cret, 'mficlo')
  call MPI_BARRIER(MPI_COMM_WORLD, ierr)

  ! Read everything sequentially
  if (rank == 0) then
    coo = -1.d0
    val = 1.d0
    call mfiope(fid, fname, MED_ACC_RDONLY, cret)
    call check(cret, 'mfiope')
    call mmhcor(fid, mesh, MED_NO_DT, MED_NO_IT, MED_FULL_INTERLACE, coo, cret)
    call check(cret, 'mmhcor')
    call mfdrvr(fid, field, MED_NO_DT, MED_NO_IT, MED_NODE, MED_NONE, &
                MED_FULL_INTERLACE, MED_ALL_CONSTITUENT, val, cret)
    call check(cret, 'mfdrvr')
    call check_values(1, nnodes)
    call mficlo(fid, cret)
    call check(cret, 'mficlo')
  end if

  print *, 'rank', rank, 'of', nprocs, ': test_par.f90 PASSED'
  call MPI_FINALIZE(ierr)

contains

  real*8 function coo_value(node, dim)
    integer, intent(in) :: node, dim
    coo_value = 10.d0*node + dim + 0.25d0
  end function

  real*8 function field_value(node, comp)
    integer, intent(in) :: node, comp
    field_value = -3.d0*node + 0.5d0*comp
  end function

  ! First node (1-based) and number of nodes in the block of a rank
  subroutine block_of(owner, first, count)
    integer, intent(in) :: owner
    integer, intent(out) :: first, count
    if (owner == 0) then
      first = 1
      count = nnodes/2
    else
      first = nnodes/2 + 1
      count = nnodes - nnodes/2
    end if
  end subroutine

  subroutine transfer_block(owner, write)
    integer, intent(in) :: owner
    logical, intent(in) :: write
    integer*8 :: coo_filter(1), val_filter(1)
    integer :: first, count
    call block_of(owner, first, count)
    call mfrall(1, coo_filter, cret)
    call check(cret, 'mfrall')
    call mfrall(1, val_filter, cret)
    call check(cret, 'mfrall')
    call mfrblc(fid, nnodes, 1, sdim, MED_ALL_CONSTITUENT, MED_FULL_INTERLACE, &
                MED_COMPACT_STMODE, MED_NO_PROFILE, first, count, 1, count, 0, &
                coo_filter(1), cret)
    call check(cret, 'mfrblc')
    call mfrblc(fid, nnodes, 1, ncomp, MED_ALL_CONSTITUENT, MED_FULL_INTERLACE, &
                MED_COMPACT_STMODE, MED_NO_PROFILE, first, count, 1, count, 0, &
                val_filter(1), cret)
    call check(cret, 'mfrblc')
    if (write) then
      call mmhcaw(fid, mesh, MED_NO_DT, MED_NO_IT, 0.d0, coo_filter, coo, cret)
      call check(cret, 'mmhcaw')
      call mfdraw(fid, field, MED_NO_DT, MED_NO_IT, 0.d0, MED_NODE, MED_NONE, &
                  MED_NO_LOCALIZATION, val_filter, val, cret)
      call check(cret, 'mfdraw')
    else
      call mmhcar(fid, mesh, MED_NO_DT, MED_NO_IT, coo_filter, coo, cret)
      call check(cret, 'mmhcar')
      call mfdrar(fid, field, MED_NO_DT, MED_NO_IT, MED_NODE, MED_NONE, val_filter, val, cret)
      call check(cret, 'mfdrar')
    end if
    call mfrdea(1, coo_filter, cret)
    call check(cret, 'mfrdea')
    call mfrdea(1, val_filter, cret)
    call check(cret, 'mfrdea')
  end subroutine

  subroutine check_values(first, count)
    integer, intent(in) :: first, count
    integer :: i, j
    do i = 1, count
      do j = 1, sdim
        if (coo((i-1)*sdim + j) /= coo_value(first + i - 1, j)) call check(-1, 'coordinate value')
      end do
      do j = 1, ncomp
        if (val((i-1)*ncomp + j) /= field_value(first + i - 1, j)) call check(-1, 'field value')
      end do
    end do
  end subroutine

  subroutine check(status, what)
    integer, intent(in) :: status
    character(len=*), intent(in) :: what
    integer :: ierr
    if (status /= 0) then
      print *, 'rank', rank, ': FAILED: ', what, status
      call flush(6)
      call MPI_ABORT(MPI_COMM_WORLD, 1, ierr)
      stop 1
    end if
  end subroutine

end program
